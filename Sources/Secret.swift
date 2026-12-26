// Secret: the one place that decides what stays on the Mac when text goes to Claude or to the phone. Only text, so the self test checks all of it.
import Foundation

enum Secret {
    static let mark = "(hidden)"
    private static func swap(_ s: String, _ p: String, _ w: String) -> String { s.replacingOccurrences(of: p, with: w, options: .regularExpression) }
    private static func has(_ s: String, _ p: String) -> Bool { s.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil }
    /// Keys whose beginning gives them away, and a name with a password in front of a site.
    private static let keys = #"\b(?:sk|pk|rk)[-_](?:ant-|live_|test_|proj-)?[A-Za-z0-9_-]{16,}|\bgh[pousr]_[A-Za-z0-9]{20,}|\bgithub_pat_[A-Za-z0-9_]{20,}|\bglpat-[A-Za-z0-9_-]{16,}|\bxox[abeprs]-[A-Za-z0-9-]{10,}|\bA(?:KIA|SIA)[A-Z0-9]{16}\b|\bAIza[A-Za-z0-9_-]{30,}|\bya29\.[A-Za-z0-9_-]{20,}|\bnpm_[A-Za-z0-9]{30,}|\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]*|(?<=://)[^/\s:@]{1,80}:[^/\s@]{1,200}(?=@)"#
    private static let block = #"-----BEGIN [A-Z ]*PRIVATE KEY(?: BLOCK)?-----(?:[^"”\[]{0,6000}?-----END [A-Z ]*PRIVATE KEY(?: BLOCK)?-----|[^"”\[]{0,6000})"#
    private static let query = #"([?&#](?:access_token|id_token|refresh_token|token|api_?key|sig|signature|password)=)[^\s&"”#]{8,}"#
    /// Cards, bank accounts and ID numbers, however they are spaced. Not an address such as 192.168.100.200, and not two dates.
    private static let long = #"(?<![\d.]|\d[ \-/])(?!(?:\d{1,3}\.){3}\d{1,3}(?![\d.]))(?!\d{1,4}[-./]\d{1,2}[-./]\d{1,4}(?:[ \-–]{1,3}\d{1,4}[-./]\d{1,2}[-./]\d{1,4})?(?![ .\-]?\d))\d(?:[ \u00A0\u2009\u202F.\-\u2010-\u2015]?\d){10,}(?!\d)"#
    private static let iban = #"\b[A-Z]{2}\d{2}(?:[ \u00A0]?[A-Z0-9]{4}){3,7}(?:[ \u00A0]?[A-Z0-9]{1,3})?\b"#
    private static let tax = #"\b[A-Z]{5}\d{4}[A-Z]\b"#
    /// "password: x". After "is" only something with a digit counts, so "the password is incorrect" stays readable.
    private static let named = #"(?i)\b(pass(?:word|phrase|code)|passwd|pwd|secret(?: key)?|api[ _-]?key|access[ _-]?token|recovery (?:code|key)|account (?:no|number)|a/c(?: no)?|cvv|cvc)\b(\.?[ \t]*(?:[:=][ \t]*["“']?|is[ \t]+(?=\S*\d)))(?!\s|\(hidden)([^\s"”',;]{3,})"#
    private static let code = #"one[- ]?time|\botp\b|\b2fa\b|passcode|security code|verification|\bverify\b|(?:login|log[- ]?in|sign[- ]?in|access) code|(?<!zip |postal |pin |qr |promo |error |country )\bcode(?: is|:)|(?<!["“])\bpin(?: is|:| no)|कोड|ओटीपी|पासवर्ड"#
    /// Everything that could let someone in, or that is worth money, becomes "(hidden)". The number of lines stays, except inside a private key.
    static func hide(_ s: String) -> String {
        var t = s; if t.contains("PRIVATE KEY") { t = swap(t, block, mark) }
        t = swap(swap(swap(swap(swap(swap(t, keys, mark), query, "$1" + mark), iban, mark), long, mark), tax, mark), named, "$1$2" + mark)
        guard has(t, code) else { return t }
        // A short code only counts on a line that speaks of one, or on the line after that. There a year is just a year.
        var near = false; return t.components(separatedBy: "\n").map { l in
            let own = has(l, code), after = near; near = own; guard own || after else { return l }
            return swap(l, #"(?<![\d@,.:/₹$€£\[×w(])(?:[A-Z]{1,2}-)?"# + (own ? "" : #"(?!(?:19|20)\d\d\b)"#) + #"\d(?:[ \-]?\d){3,7}(?![\d:%/×])(?!\])"#, mark)
        }.joined(separator: "\n")
    }
    /// The name of a field whose content is nobody's business, in the words that people put on forms.
    static func field(_ name: String) -> Bool { has(name, #"password|passcode|passphrase|\bpin\b(?! ?code)|cvv|cvc|card number|\botp\b|security code|aadhaar|\bpan\b|ifsc|account number|पासवर्ड|ओटीपी"#) }
    /// One copied word that looks like a password: letters, digits and a sign, but no address, link or file.
    static func looks(_ s: String) -> Bool { (8...64).contains(s.count) && !has(s, #"\s|://|^[\w.+-]+@[\w.-]+$|^[~/]"#) && has(s, #"\p{L}"#) && has(s, #"\d"#) && has(s, #"[!#$%^&*+=?~@]"#) }
    /// Pages that hold passwords, by address.
    static func vault(_ url: String) -> Bool { has(url, #"^(chrome|edge|brave|vivaldi|opera)://(password-manager|settings/passwords|wallet/passwords)|^about:logins|^https://(vault\.bitwarden\.(com|eu)|(?!(www|support|blog|developer|status)\.)[\w-]+\.1password\.(com|eu|ca)/|(vault\.)?lastpass\.com/vault|app\.dashlane\.com|pass\.proton\.me|app\.nordpass\.com|keepersecurity\.(com|eu)/vault|passwords\.google\.com)"#) }
    /// Windows of a browser's private mode say so at the end of their title.
    static func closed(_ title: String) -> Bool { has(title, #"(private browsing|incognito|inprivate|privates surfen|navigation privée|navegación privada|navegação anônima|inkognito)[)\]]?$"#) }
}
