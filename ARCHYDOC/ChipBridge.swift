import Foundation
import NFCPassportReader

/// Lecture de la puce (NFCPassportReader : PACE CAN/MRZ, repli BAC, authentification de puce, authentification
/// active avec le défi du serveur). Les fichiers bruts sont renvoyés à l'application web, qui les transmet au
/// serveur ARCHYDOC pour vérification (signature de l'État, hachages, anti-clonage). Rien n'est conservé.
@MainActor
final class ChipBridge {

    var send: ((String) -> Void)?
    private var busy = false

    func read(json: String) {
        guard let data = json.data(using: .utf8),
              let req = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let id = req["id"] as? String else { return }
        if busy { return finish(id, ["ok": false, "error": "Une lecture est déjà en cours."]) }
        busy = true

        let can = (req["can"] as? String) ?? ""
        let key: PassportAccessKey
        if !can.isEmpty {
            key = .can(can)
        } else {
            guard let doc = req["documentNumber"] as? String, let birth = req["birthDate"] as? String,
                  let exp = req["expiryDate"] as? String else {
                busy = false
                return finish(id, ["ok": false, "error": "Données d'accès incomplètes."])
            }
            key = .mrz(Self.mrzKey(doc: doc, birth: birth, expiry: exp))
        }
        let challenge = (req["challenge"] as? String).flatMap(Self.hexBytes)

        Task {
            defer { self.busy = false }
            do {
                let reader = PassportReader()
                let p = try await reader.readPassport(
                    accessKey: key, tags: [.COM, .SOD, .DG1, .DG2, .DG14, .DG15], aaChallenge: challenge,
                    skipSecureElements: true, skipCA: false, skipPACE: false, useExtendedMode: false,
                    customDisplayMessage: Self.message)
                var chip: [String: Any] = [:]
                let groups: [(DataGroupId, String)] = [(.COM, "com"), (.SOD, "sod"), (.DG1, "dg1"), (.DG2, "dg2"),
                                                       (.DG14, "dg14"), (.DG15, "dg15")]
                for (dg, name) in groups {
                    if let g = p.getDataGroup(dg) { chip[name] = Data(g.data).base64EncodedString() }
                }
                if !p.activeAuthenticationSignature.isEmpty {
                    chip["aa"] = ["signature": Data(p.activeAuthenticationSignature).base64EncodedString()]
                }
                var meta: [String: Any] = ["plateforme": "ios", "lecteur": "NFCPassportReader"]
                meta["acces"] = p.PACEStatus == .success ? (can.isEmpty ? "PACE-MRZ" : "PACE-CAN") : "BAC"
                switch p.chipAuthenticationStatus {
                case .success: meta["authentification_puce"] = "OK"
                case .failed: meta["authentification_puce"] = "ECHEC"
                default: break
                }
                chip["meta"] = meta
                self.finish(id, ["ok": true, "chip": chip])
            } catch let e as NFCPassportReaderError {
                self.finish(id, ["ok": false, "error": Self.describe(e)])
            } catch {
                self.finish(id, ["ok": false, "error": "Lecture de la puce impossible : \(error.localizedDescription)"])
            }
        }
    }

    private func finish(_ id: String, _ result: [String: Any]) {
        guard let d = try? JSONSerialization.data(withJSONObject: result),
              let s = String(data: d, encoding: .utf8),
              let idj = try? JSONSerialization.data(withJSONObject: [id]),
              let ids = String(data: idj, encoding: .utf8) else { return }
        // ids = ["identifiant"] : on passe le premier élément et le résultat en objet JSON
        send?("window.archyNativeCallback&&window.archyNativeCallback(\(ids)[0],\(s))")
    }

    // MARK: Clé d'accès BAC/PACE-MRZ : n° (9 car. min.) + clé, naissance + clé, expiration + clé (OACI 9303-11)
    static func mrzKey(doc: String, birth: String, expiry: String) -> String {
        var d = doc.uppercased().filter { $0.isLetter || $0.isNumber }
        while d.count < 9 { d += "<" }
        return d + check(d) + birth + check(birth) + expiry + check(expiry)
    }

    static func check(_ s: String) -> String {
        let w = [7, 3, 1]
        var sum = 0
        for (i, c) in s.enumerated() {
            let v: Int
            if let n = c.wholeNumberValue { v = n } else if c == "<" { v = 0 } else {
                v = Int(c.asciiValue ?? 65) - 55
            }
            sum += v * w[i % 3]
        }
        return String(sum % 10)
    }

    static func hexBytes(_ s: String) -> [UInt8]? {
        guard s.count % 2 == 0, s.count >= 16 else { return nil }
        var out: [UInt8] = []
        var i = s.startIndex
        while i < s.endIndex {
            let j = s.index(i, offsetBy: 2)
            guard let b = UInt8(s[i..<j], radix: 16) else { return nil }
            out.append(b)
            i = j
        }
        return out
    }

    static func message(_ m: NFCViewDisplayMessage) -> String? {
        switch m {
        case .requestPresentPassport:
            return "Placez le haut du téléphone contre la puce du document et ne bougez plus."
        case .authenticatingWithPassport(let p):
            return "Accès sécurisé à la puce… \(p) %"
        case .readingDataGroupProgress(let dg, let p):
            return (dg == .DG2 ? "Lecture de la photo… " : "Lecture des données… ") + "\(p) %"
        case .activeAuthentication:
            return "Authentification anti-clonage…"
        case .successfulRead:
            return "Puce lue."
        case .error(let e):
            return describe(e)
        }
    }

    static func describe(_ e: NFCPassportReaderError) -> String {
        switch e {
        case .InvalidMRZKey, .InvalidCAN:
            return "Accès refusé par la puce : vérifiez le numéro du document et les dates (ou le code CAN)."
        case .ConnectionError, .TagNotValid:
            return "Contact perdu avec la puce : maintenez le document immobile contre le téléphone."
        case .MoreThanOneTagFound:
            return "Plusieurs cartes détectées : n'en présentez qu'une seule."
        case .TimeOutError:
            return "Délai dépassé : recommencez la lecture."
        case .UserCanceled:
            return "Lecture annulée."
        case .NFCNotSupported:
            return "Cet iPhone ne permet pas la lecture NFC."
        case .InvalidDataPassed(let s):
            return s.contains("CAN") ? "Ce document ne prend pas en charge le code CAN : utilisez les données MRZ." : s
        default:
            return "Lecture de la puce impossible (\(e))."
        }
    }
}
