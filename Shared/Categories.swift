import Foundation

/// Category name helpers: the same reading as Android's `Categories` (Matcher.kt), so a provider's categories land
/// in the same folders on every device (3.34). Keep the two in step.
enum Categories {
    /// Characters that end a category's prefix: "UK | Sports", "ARG: Deportes", "US ┃ NBA", "BIH » Sport". "|" wins over ":".
    static let separators = ["|", "｜", "┃", "│", "▎", "▏", ":", "»", "➾", "➔", "→", "•", "★", "✪", "◉"]

    private static func isTrim(_ c: Character) -> Bool {
        c.isWhitespace || separators.contains(String(c)) || c == "-" || c == "–"
    }

    static func trimmed(_ s: Substring) -> String { trimmed(String(s)) }
    /// Trims spaces, separators and dashes from both ends.
    static func trimmed(_ s: String) -> String {
        var t = Substring(s)
        while let f = t.first, isTrim(f) { t = t.dropFirst() }
        while let l = t.last, isTrim(l) { t = t.dropLast() }
        return String(t)
    }

    /// "UK | Sky Sports" → ("UK", "Sky Sports").
    static func split(_ raw: String) -> (prefix: String?, rest: String) {
        var n = Substring(raw)
        let edge: (Character) -> Bool = { $0.isWhitespace || separators.contains(String($0)) }
        while let f = n.first, edge(f) { n = n.dropFirst() }
        while let l = n.last, edge(l) { n = n.dropLast() }
        let name = String(n)
        for sep in separators {
            if let r = name.range(of: sep) {
                let head = name[..<r.lowerBound].trimmingCharacters(in: .whitespaces)
                let tail = trimmed(name[r.upperBound...])
                if !head.isEmpty && head.count <= 24 { return (head, tail.isEmpty ? name : tail) }
            }
        }
        return (nil, name)
    }

    static func words(_ text: String) -> [String] {
        text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }

    static func isAllDay(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.contains("24/7") || lower.contains("24-7") || lower.contains("24x7") || words(name).contains("247")
    }

    static func isUHD(_ name: String) -> Bool {
        let w = Set(words(name))
        return !w.isDisjoint(with: ["4k", "uhd", "2160p", "2160"]) || name.contains("ᵁᴴᴰ") || name.contains("⁴ᴷ")
    }

    /// Pay-per-view and event categories: Sports › PPV, never a country.
    static func isPPV(_ name: String) -> Bool {
        let lower = name.lowercased()
        return words(name).contains("ppv") || lower.contains("pay per view") || lower.contains("pay-per-view")
    }

    // MARK: Countries

    /// The country (or language) a category is for: a prefix before a separator ("BIH | Sport", "ARG: Deportes"),
    /// a code in brackets ("[US] ESPN"), a leading code with no separator ("USA NBA"), a flag (🇦🇷), or a name that
    /// starts with a country ("Brazil Globo"). `rest` is the name without it.
    struct Country: Hashable {
        let name: String
        let own: Bool
        let rest: String
    }

    private struct Entry {
        let name: String
        let own: Bool
    }

    /// Display name (* = English-speaking, kept under Country instead of Country › Foreign) = codes and names.
    /// The same table as Android's Matcher.kt.
    private static let table = """
USA*=us,usa,united states
UK*=uk,gb,gbr,england,united kingdom,britain,great britain,scotland,wales
Canada*=ca,can,canada
Australia*=au,aus,australia
New Zealand*=nz,nzl,new zealand
Ireland*=ie,irl,ireland
Caribbean*=car,carib,caribbean
Arabic=ar,arb,arab,arabic,arabia
Latino=lat,latam,latino,latin,latina
Ex-Yu=exyu,ex-yu
Balkan=balkan
Africa=afr,africa,african
Brazil=br,bra,brazil,brasil,brazilian
Mexico=mx,mex,mexico,mexican
Argentina=arg,argentina
Spain=es,esp,spain,espana
Portugal=pt,prt,por,portugal
France=fr,fra,france
Germany=de,deu,ger,germany,deutschland
Italy=it,ita,italy,italia
Netherlands=nl,nld,ned,netherlands,holland
Belgium=be,bel,belgium
Luxembourg=lu,lux,luxembourg
Switzerland=ch,che,sui,switzerland,swiss
Austria=at,aut,austria
Poland=pl,pol,poland,polska
Czechia=cz,cze,czech,czechia
Slovakia=sk,svk,slovakia
Hungary=hu,hun,hungary
Romania=ro,rou,rom,romania
Bulgaria=bg,bgr,bul,bulgaria
Serbia=rs,srb,serbia
Croatia=hr,hrv,cro,croatia
Bosnia=ba,bih,bosnia
Montenegro=mne,montenegro
Macedonia=mk,mkd,macedonia
Slovenia=si,svn,slo,slovenia
Albania=al,alb,albania
Kosovo=xk,kos,kosovo
Greece=gr,grc,gre,greece,greek
Cyprus=cy,cyp,cyprus
Malta=mt,mlt,malta
Turkey=tr,tur,turkey,turkiye
Russia=ru,rus,russia
Ukraine=ua,ukr,ukraine
Belarus=by,blr,belarus
Lithuania=lt,ltu,lithuania
Latvia=lv,lva,latvia
Estonia=ee,est,estonia
Finland=fi,fin,finland
Sweden=se,swe,sweden
Norway=no,nor,norway
Denmark=dk,dnk,den,denmark
Iceland=is,isl,iceland
Nordic=nordic,scandinavia
Georgia=ge
Armenia=arm,armenia
Azerbaijan=az,aze,azerbaijan
Kazakhstan=kz,kaz,kazakhstan
Uzbekistan=uz,uzb,uzbekistan
Israel=il,isr,israel
Iran=ir,irn,iran,persian,farsi
Iraq=iq,irq,iraq
Syria=sy,syr,syria
Lebanon=lb,lbn,lebanon
Jordan=jo,jor
Saudi Arabia=sa,sau,ksa,saudi
UAE=ae,uae,emirates
Qatar=qa,qat,qatar
Kuwait=kw,kwt,kuwait
Bahrain=bh,bhr,bahrain
Oman=om,omn,oman
Yemen=ye,yem,yemen
Egypt=eg,egy,egypt
Morocco=ma,mar,morocco,maroc
Algeria=dz,dza,alg,algeria
Tunisia=tn,tun,tunisia
Libya=ly,lby,libya
Nigeria=ng,nga,nigeria
Ghana=gh,gha,ghana
Kenya=ke,ken,kenya
Ethiopia=et,eth,ethiopia
Somalia=so,som,somalia,somali
South Africa=za,zaf,rsa,south africa
India=in,ind,india,indian,hindi,punjabi,tamil,telugu
Pakistan=pk,pak,pakistan,urdu
Bangladesh=bd,bgd,bangladesh,bangla
Sri Lanka=lk,lka,sri lanka
Nepal=np,npl,nepal
Afghanistan=af,afg,afghanistan,afghan
Kurdish=ku,kurdish
Philippines=ph,phl,phi,philippines,filipino
Indonesia=id,idn,indonesia
Malaysia=my,mys,malaysia
Singapore=sg,sgp,singapore
Thailand=th,tha,thailand,thai
Vietnam=vn,vnm,vietnam
Cambodia=kh,khm,cambodia
China=cn,chn,china,chinese
Hong Kong=hk,hkg,hong kong
Taiwan=tw,twn,taiwan
Japan=jp,jpn,japan
Korea=kr,kor,korea
Puerto Rico=pr,pri,puerto rico
Dominican Republic=do,dom,dominican
Haiti=ht,hti,haiti
Cuba=cu,cub,cuba
Jamaica=jm,jam,jamaica
Trinidad=tt,tto,trinidad
Costa Rica=cr,cri,costa rica
Panama=pa,pan,panama
Nicaragua=ni,nic,nicaragua
Honduras=hn,hnd,honduras
El Salvador=sv,slv,el salvador
Guatemala=gt,gtm,guatemala
Colombia=co,col,colombia
Venezuela=ve,ven,venezuela
Ecuador=ec,ecu,ecuador
Peru=pe,per,peru
Bolivia=bo,bol,bolivia
Chile=cl,chile
Uruguay=uy,ury,uru,uruguay
Paraguay=py,pry,par,paraguay
Quebec=quebec
Russian=russian
Spanish=spanish
Portuguese=portuguese
French=french,francais
German=german
Italian=italian
"""

    private static let lookup: [String: Entry] = {
        var map: [String: Entry] = [:]
        for line in table.split(separator: "\n") {
            guard let eq = line.firstIndex(of: "="), eq > line.startIndex else { continue }
            let before = line[..<eq]
            let own = before.hasSuffix("*")
            let entry = Entry(name: String(own ? before.dropLast() : before), own: own)
            for token in line[line.index(after: eq)...].split(separator: ",") {
                map[token.trimmingCharacters(in: .whitespaces)] = entry
            }
        }
        return map
    }()

    /// Country names (not codes), longest first, for "Brazil Globo" and "Costa Rica | …".
    private static let names: [String] = lookup.keys.filter { $0.count >= 4 && $0 != "arab" }
        .sorted { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }

    /// Three-letter codes that are also common words or team/time abbreviations: only taken before a separator.
    private static let bareExceptions: Set<String> = ["and", "are", "per", "col", "dom", "mar", "pan", "jam", "cub",
                                                       "den", "par", "rom", "est", "arm", "ind", "ken", "can"]

    private static func entry(_ token: String) -> Entry? {
        var t = Substring(token.lowercased())
        let drop: (Character) -> Bool = { !$0.isLetter && !$0.isNumber && $0 != "-" }
        while let f = t.first, drop(f) { t = t.dropFirst() }
        while let l = t.last, drop(l) { t = t.dropLast() }
        return lookup[String(t)]
    }

    /// A whole phrase: "BIH", "Costa Rica", "USA SPORTS" (first word), "SPORTS ARG" (last word).
    private static func phrase(_ text: String) -> Entry? {
        var s = Substring(text.trimmingCharacters(in: .whitespaces))
        let drop: (Character) -> Bool = { !$0.isLetter && !$0.isNumber }
        while let f = s.first, drop(f) { s = s.dropFirst() }
        while let l = s.last, drop(l) { s = s.dropLast() }
        let t = String(s)
        if let e = entry(t) { return e }
        let lower = t.lowercased()
        if let n = names.first(where: { lower.hasPrefix($0 + " ") }) { return lookup[n] }
        let parts = t.split(separator: " ").map(String.init)
        if parts.count > 1 {
            for w in [parts[0], parts[parts.count - 1]] {
                // A short code inside a longer prefix only counts in capitals ("US NBA", not "In Play").
                if w.count <= 3 && w != w.uppercased() { continue }
                if let e = entry(w) { return e }
            }
        }
        return nil
    }

    /// A flag's two-letter code and the name without the flag.
    private static func flag(_ name: String) -> (code: String, without: String)? {
        let scalars = Array(name.unicodeScalars)
        guard scalars.count >= 2 else { return nil }
        for i in 0..<(scalars.count - 1) {
            let a = Int(scalars[i].value) - 0x1F1E6, b = Int(scalars[i + 1].value) - 0x1F1E6
            if (0...25).contains(a) && (0...25).contains(b) {
                let letters = "abcdefghijklmnopqrstuvwxyz".map(String.init)
                var view = String.UnicodeScalarView()
                view.append(contentsOf: scalars[..<i])
                view.append(contentsOf: scalars[(i + 2)...])
                return (letters[a] + letters[b], String(view))
            }
        }
        return nil
    }

    static func country(_ raw: String) -> Country? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return nil }
        // A flag anywhere: 🇦🇷 ARG | TyC → Argentina.
        // A flag is an ISO code: 🇦🇷 is Argentina, though "AR |" as text means Arabic.
        if let f = flag(name), let e = lookup[["gb": "uk", "ar": "arg"][f.code] ?? f.code] {
            let without = trimmed(f.without)
            let inner = country(without)
            let rest = (inner?.name == e.name ? inner?.rest : nil) ?? without
            return Country(name: e.name, own: e.own, rest: rest.isEmpty ? name : rest)
        }
        let (prefix, rest) = split(name)
        if let prefix {
            if let e = phrase(prefix) { return Country(name: e.name, own: e.own, rest: rest) }
            // "SPORTS | ARG": a plain prefix and just a country after it.
            if let e = entry(rest) { return Country(name: e.name, own: e.own, rest: prefix) }
            return nil
        }
        // "[US] ESPN", "(ARG) TyC"
        if name.first == "[" || name.first == "(" {
            if let close = name.firstIndex(where: { $0 == "]" || $0 == ")" }),
               name.distance(from: name.startIndex, to: close) > 1 {
                if let e = entry(String(name[name.index(after: name.startIndex)..<close])) {
                    let r = trimmed(name[name.index(after: close)...])
                    return Country(name: e.name, own: e.own, rest: r.isEmpty ? name : r)
                }
            }
        }
        // "USA NBA", "ARG - TyC": a leading code in capitals.
        let first = String(name.prefix(while: { $0.isLetter }))
        if (2...3).contains(first.count) && first == first.uppercased() && first.count < name.count {
            let lower = first.lowercased()
            if let e = lookup[lower], (first.count == 3 && !bareExceptions.contains(lower)) || (e.own && lower != "can") {
                let next = name[name.index(name.startIndex, offsetBy: first.count)]
                if !(next.isLetter || next.isNumber) {
                    let r = trimmed(name.dropFirst(first.count))
                    return Country(name: e.name, own: e.own, rest: r.isEmpty ? name : r)
                }
            }
        }
        // "Brazil Globo", "Costa Rica"
        let lower = name.lowercased()
        if let n = names.first(where: { lower == $0 || lower.hasPrefix($0 + " ") }), let e = lookup[n] {
            let r = trimmed(name.dropFirst(n.count))
            return Country(name: e.name, own: e.own, rest: r.isEmpty ? name : r)
        }
        return nil
    }

    /// The country or language of a foreign category ("BR |", "BIH |", "Brazil |", "Latino …"), not US/UK/Canada…
    static func foreignCountry(_ name: String) -> String? {
        guard let c = country(name), !c.own else { return nil }
        return c.name
    }
}
