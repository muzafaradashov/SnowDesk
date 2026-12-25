#if STORE_BUILD
import Foundation
import Security
import IOKit
import CryptoKit

struct LicenseReceipt: Codable, Equatable {
    let key: String
    let instance: String
    let product: String
    var verifiedAt: Date

    func usableOffline(at date: Date) -> Bool {
        (0..<(7 * 86400)).contains(date.timeIntervalSince(verifiedAt))
    }
}

enum LicenseError: LocalizedError {
    case unavailable, rejected, wrongProduct, limit, storage, releaseFailed

    var errorDescription: String? {
        switch self {
        case .unavailable: return "Couldn’t reach the licensing service. Check your connection and try again."
        case .rejected: return "This activation is no longer valid. Check your SnowDesk license key."
        case .wrongProduct: return "This key belongs to a different product. Use your SnowDesk key."
        case .limit: return "This key may already be in use. Deactivate it on your previous Mac, or contact support with your order ID."
        case .storage: return "SnowDesk needs access to your login Keychain to save this activation. Unlock it and try again."
        case .releaseFailed: return "Couldn’t confirm deactivation. Contact support with your order ID if your key is still in use."
        }
    }
}

struct LicenseStore {
    private let query: [String: Any]

    init(product: String, test: Bool) throws {
        // Keep the machine binding local. Never send a Mac name or hardware identifier.
        let device = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        guard device != 0 else { throw LicenseError.storage }
        defer { IOObjectRelease(device) }
        guard let uuid = IORegistryEntryCreateCFProperty(device, "IOPlatformUUID" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? String, !uuid.isEmpty else { throw LicenseError.storage }
        let slot = SHA256.hash(data: Data((product + uuid).utf8)).compactMap { String(format: "%02x", $0) }.joined()
        query = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: test ? "SnowDesk License (test)" : "SnowDesk License",
            kSecAttrAccount as String: slot,
            kSecAttrSynchronizable as String: false
        ]
    }

    func read() throws -> LicenseReceipt? {
        var request = query
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let bytes = result as? Data,
              let receipt = try? JSONDecoder().decode(LicenseReceipt.self, from: bytes)
        else { throw LicenseError.storage }
        return receipt
    }

    func save(_ receipt: LicenseReceipt) throws {
        let bytes = try JSONEncoder().encode(receipt)
        let value = [kSecValueData as String: bytes]
        var status = SecItemUpdate(query as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound {
            var fields = query
            fields[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            fields[kSecValueData as String] = bytes
            status = SecItemAdd(fields as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw LicenseError.storage }
    }

    func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw LicenseError.storage }
    }
}

private final class LicenseTransport: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil) // The request contains a license key. Never forward it.
    }
}

struct LicenseAPI {
    let product: String
    let test: Bool
    // For Polar, product is the UUID of the dedicated SnowDesk license benefit.
    var polarOrganization: String? = nil
    var transferOrigin: URL? = nil
    var session = URLSession(configuration: .ephemeral)

    private struct PolarKey: Decodable {
        let organization_id: String
        let benefit_id: String
        let status: String
        let limit_activations: Int?
        struct Slot: Decodable { let id: String }
        let activation: Slot?
        func grants(_ api: LicenseAPI) -> Bool {
            organization_id == api.polarOrganization && benefit_id == api.product
                && status == "granted" && limit_activations == 1
        }
    }

    private func request(_ action: String, _ body: [String: String]) async throws -> Data {
        let base: String
        if let transferOrigin {
            base = transferOrigin.absoluteString + "/api/transfer/license/"
        } else if polarOrganization != nil {
            base = (test ? "https://sandbox-api.polar.sh" : "https://api.polar.sh")
                + "/v1/customer-portal/license-keys/"
        } else {
            base = (test ? "https://test.dodopayments.com" : "https://live.dodopayments.com") + "/licenses/"
        }
        var req = URLRequest(url: URL(string: base + action)!, timeoutInterval: 12)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if polarOrganization != nil { req.setValue("2026-10", forHTTPHeaderField: "Polar-Version") }
        req.httpBody = try JSONEncoder().encode(body)
        let response: (Data, URLResponse)
        do { response = try await session.data(for: req, delegate: LicenseTransport()) }
        catch { throw LicenseError.unavailable }
        switch (response.1 as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200...299: return response.0
        case 409 where action == "activate" && transferOrigin != nil: throw LicenseError.limit
        case 403 where action == "activate" && polarOrganization != nil: throw LicenseError.limit
        case 422 where action == "activate" && polarOrganization == nil: throw LicenseError.limit
        case 400, 403, 404, 422: throw LicenseError.rejected
        default: throw LicenseError.unavailable
        }
    }

    func activate(_ key: String) async throws -> LicenseReceipt {
        if transferOrigin != nil {
            struct Activation: Decodable { let id: String }
            let defaults = UserDefaults.standard
            let installationKey = "SnowDeskTransferInstallationID"
            let instance = defaults.string(forKey: installationKey) ?? UUID().uuidString.lowercased()
            defaults.set(instance, forKey: installationKey)
            let data = try await request("activate", ["key": key, "product": product, "instance": instance])
            guard let activation = try? JSONDecoder().decode(Activation.self, from: data), activation.id == instance
            else { throw LicenseError.unavailable }
            return LicenseReceipt(key: key, instance: instance, product: product, verifiedAt: Date())
        }
        if let org = polarOrganization {
            struct Created: Decodable { let id: String; let license_key: PolarKey? }
            let data = try await request("activate", ["key": key, "organization_id": org, "label": "SnowDesk for Mac"])
            guard let result = try? JSONDecoder().decode(Created.self, from: data), !result.id.isEmpty
            else { throw LicenseError.unavailable }
            let receipt = LicenseReceipt(key: key, instance: result.id, product: product, verifiedAt: Date())
            guard result.license_key?.grants(self) == true else {
                try await deactivate(receipt)
                throw LicenseError.wrongProduct
            }
            return receipt
        }
        struct Activation: Decodable {
            struct Product: Decodable { let product_id: String }
            let id: String
            let product: Product?
        }
        let data = try await request("activate", ["license_key": key, "name": "SnowDesk for Mac"])
        guard let result = try? JSONDecoder().decode(Activation.self, from: data),
              !result.id.isEmpty else { throw LicenseError.unavailable }
        let receipt = LicenseReceipt(key: key, instance: result.id, product: product, verifiedAt: Date())
        guard result.product?.product_id == product else {
            // Dodo creates a slot before it tells us which product owns this key.
            try await deactivate(receipt)
            throw LicenseError.wrongProduct
        }
        return receipt
    }

    func verify(_ receipt: LicenseReceipt, now: Date = Date()) async throws -> LicenseReceipt {
        struct Result: Decodable { let valid: Bool }
        guard receipt.product == product, !receipt.instance.isEmpty, !receipt.key.isEmpty else {
            throw LicenseError.rejected
        }
        let data: Data
        do {
            if transferOrigin != nil {
                data = try await request("validate", ["key": receipt.key, "product": product, "instance": receipt.instance])
            } else if let org = polarOrganization {
                data = try await request("validate", ["key": receipt.key, "organization_id": org,
                                                      "activation_id": receipt.instance, "benefit_id": product])
            } else {
                data = try await request("validate", ["license_key": receipt.key, "license_key_instance_id": receipt.instance])
            }
        } catch LicenseError.unavailable where receipt.usableOffline(at: now) {
            return receipt // A network failure must never extend the offline period.
        }
        if polarOrganization != nil {
            guard let grant = try? JSONDecoder().decode(PolarKey.self, from: data),
                  grant.grants(self), grant.activation?.id == receipt.instance else { throw LicenseError.rejected }
        } else {
            guard let result = try? JSONDecoder().decode(Result.self, from: data) else { throw LicenseError.unavailable }
            guard result.valid else { throw LicenseError.rejected }
        }
        var verified = receipt
        verified.verifiedAt = now
        return verified
    }

    func deactivate(_ receipt: LicenseReceipt) async throws {
        do {
            if transferOrigin != nil {
                _ = try await request("deactivate", ["key": receipt.key, "product": product, "instance": receipt.instance])
            } else if let org = polarOrganization {
                _ = try await request("deactivate", ["key": receipt.key, "organization_id": org,
                                                      "activation_id": receipt.instance])
            } else {
                _ = try await request("deactivate", ["license_key": receipt.key, "license_key_instance_id": receipt.instance])
            }
        } catch { throw LicenseError.releaseFailed }
    }
}
#endif
