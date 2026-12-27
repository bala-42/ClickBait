import Foundation

/// Free sources beyond Wikipedia and the developer docs (user's ask, 2026-12-27: "why stop at
/// Wikipedia"): no accounts, no keys. Each is asked only when the words call for it; all but Mwmbl,
/// the open web search, answer with facts rather than pages. Checked live 2026-12-27.
enum OpenSources {
    /// The ones that suit the question, before the general ones.
    static func picked(for text: String) -> [WebSource] {
        func has(_ pattern: String) -> Bool { text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
        if has(weather) { return [.weather] }
        if currencies(in: text).count > 1 { return [.currency] }
        var picked: [WebSource] = []
        if has(#"\b(?:define|definition|meaning\s+of|etymology|synonyms?|what\s+does\s+\S+(?:\s+\S+)?\s+mean)\b"#) { picked.append(.wiktionary) }
        if has(#"\b(?:books?|novels?|authors?)\b|\bwho\s+wrote\b"#) { picked.append(.openLibrary) }
        if has(#"\b(?:stud(?:y|ies)|research|clinical|trials?|symptoms?|diseases?|treatments?|vitamins?|supplements?|side\s+effects|dos(?:e|age)|medications?)\b"#) { picked.append(.papers) }
        if has(#"\bversions?\b|\breleases?\b"#) { picked.append(.versions) }
        return picked
    }

    static let weather = #"\b(?:weather|forecast|humidity|how\s+(?:hot|cold)|(?:will|going\s+to|does|is)\b.{0,20}\brain(?:ing)?)\b"#

    static let currencyNames: [(pattern: String, code: String)] = [
        ("singapore dollars?|sgd", "SGD"), ("australian dollars?|aud", "AUD"), ("canadian dollars?|cad", "CAD"),
        ("hong kong dollars?|hkd", "HKD"), ("new zealand dollars?|nzd", "NZD"), ("us dollars?|u\\.s\\. dollars?|american dollars?|usd", "USD"),
        ("euros?|eur", "EUR"), ("british pounds?|pounds? sterling|gbp", "GBP"), ("japanese yen|yen|jpy", "JPY"),
        ("ringgit|myr", "MYR"), ("indian rupees?|rupees?|inr", "INR"), ("yuan|renminbi|rmb|cny", "CNY"), ("baht|thb", "THB"),
        ("rupiah|idr", "IDR"), ("korean won|krw", "KRW"), ("swiss francs?|chf", "CHF"), ("philippine pesos?|php", "PHP"),
    ]

    /// The currencies named, in the order they're said.
    static func currencies(in text: String) -> [String] {
        let found = currencyNames.compactMap { name in
            text.range(of: "\\b(?:\(name.pattern))\\b", options: [.regularExpression, .caseInsensitive]).map { (at: $0.lowerBound, code: name.code) }
        }
        return found.sorted { $0.at < $1.at }.map(\.code)
    }

    /// The query's own words, without the ones that only say what kind of thing is wanted.
    static func subject(_ query: String, without pattern: String) -> String {
        query.replacingOccurrences(of: "\\b(?:\(pattern))\\b", with: " ", options: [.regularExpression, .caseInsensitive])
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func fetch(_ source: WebSource, query: String, session: URLSession) async -> [WebDocument] {
        func json(_ base: String, _ items: [(String, String)] = []) async -> Any? {
            guard let url = items.isEmpty ? URL(string: base) : WebRequests.url(base, items), let data = await WebFetcher.get(url, session: session) else { return nil }
            return try? JSONSerialization.jsonObject(with: data)
        }
        func document(_ title: String, _ page: String, _ text: String) -> [WebDocument] {
            URL(string: page).map { [WebDocument(title: title, url: $0, text: text, source: source)] } ?? []
        }
        switch source {
        case .openWeb:
            guard let found = await json("https://api.mwmbl.org/search/", [("s", query)]) else { return [] }
            return await WebFetcher.whole(mwmbl(found), session: session, reading: HTMLText.readable)
        case .weather:
            let place = subject(query, without: "weather|forecast|current|currently|today|tonight|tomorrow|now|this|week|weekend|temperature|humidity|rain|raining|will|it|is|in|the|for|at|how|hot|cold|what|whats")
            guard !place.isEmpty, let found = await json("https://geocoding-api.open-meteo.com/v1/search", [("name", place), ("count", "1")]) as? [String: Any],
                  let spot = (found["results"] as? [[String: Any]])?.first, let latitude = spot["latitude"] as? Double, let longitude = spot["longitude"] as? Double,
                  let sky = await json("https://api.open-meteo.com/v1/forecast", [
                      ("latitude", "\(latitude)"), ("longitude", "\(longitude)"), ("current", "temperature_2m,relative_humidity_2m,precipitation,wind_speed_10m"),
                      ("daily", "temperature_2m_max,temperature_2m_min,precipitation_probability_max"), ("forecast_days", "7"), ("timezone", "auto"),
                  ]) as? [String: Any], let text = forecast(sky) else { return [] }
            let name = [spot["name"], spot["country"]].compactMap { $0 as? String }.joined(separator: ", ")
            return document("Weather in \(name)", "https://open-meteo.com/", "Weather in \(name). \(text)")
        case .currency:
            let codes = currencies(in: query)
            guard codes.count > 1, let found = await json("https://api.frankfurter.dev/v1/latest", [("base", codes[0]), ("symbols", codes[1])]) as? [String: Any],
                  let rate = (found["rates"] as? [String: Any])?[codes[1]] as? Double, let date = found["date"] as? String else { return [] }
            return document("\(codes[0]) to \(codes[1])", "https://frankfurter.dev/", "1 \(codes[0]) = \(rate) \(codes[1]) on \(date) (central bank reference rate; banks and card companies charge more).")
        case .wiktionary:
            let word = subject(query, without: "define|definition|meaning|etymology|synonyms?|word|english|what|does|mean|the|of|a").lowercased().replacingOccurrences(of: " ", with: "_")
            guard let path = word.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed), !word.isEmpty,
                  let found = await json("https://en.wiktionary.org/api/rest_v1/page/definition/\(path)") as? [String: Any] else { return [] }
            return document(word.replacingOccurrences(of: "_", with: " "), "https://en.wiktionary.org/wiki/\(path)", definitions(found))
                .filter { !$0.text.isEmpty }
        case .openLibrary:
            guard let found = await json("https://openlibrary.org/search.json", [
                ("q", subject(query, without: "books?|novels?|authors?|who|wrote|written|by|of|the")), ("limit", "4"), ("fields", "title,author_name,first_publish_year,key"),
            ]) as? [String: Any], let books = found["docs"] as? [[String: Any]] else { return [] }
            return books.flatMap { book -> [WebDocument] in
                guard let title = book["title"] as? String, let writers = book["author_name"] as? [String], let key = book["key"] as? String else { return [] }
                let year = (book["first_publish_year"] as? Int).map { ", first published in \($0)" } ?? ""
                return document(title, "https://openlibrary.org\(key)", "The book \"\(title)\" is by \(writers.prefix(3).joined(separator: ", "))\(year).")
            }
        case .papers:
            guard let found = await json("https://www.ebi.ac.uk/europepmc/webservices/rest/search", [
                ("query", query), ("format", "json"), ("pageSize", "4"), ("resultType", "core"),
            ]) as? [String: Any], let papers = (found["resultList"] as? [String: Any])?["result"] as? [[String: Any]] else { return [] }
            return papers.flatMap { paper -> [WebDocument] in
                guard let title = paper["title"] as? String, let abstract = paper["abstractText"] as? String, let id = paper["id"] as? String,
                      let kind = paper["source"] as? String else { return [] }
                return document(title, "https://europepmc.org/article/\(kind)/\(id)", "Study, \(paper["pubYear"] as? String ?? "undated"): \(title)\n\n\(HTMLText.readable(abstract))")
            }
        case .versions:
            let name = subject(query, without: "latest|newest|current|stable|versions?|releases?|released|date|number|programming|language|framework|library|software|app|of|the|what|is")
            let slug = name.lowercased().replacingOccurrences(of: " ", with: "-")
            guard !slug.isEmpty, slug.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-.+".contains($0)) }) else { return [] }
            if let product = (await json("https://endoflife.date/api/v1/products/\(slug)") as? [String: Any])?["result"] as? [String: Any],
               let latest = ((product["releases"] as? [[String: Any]])?.first)?["latest"] as? [String: Any], let version = latest["name"] as? String {
                let label = product["label"] as? String ?? name
                return document(label, "https://endoflife.date/\(slug)", "The latest version of \(label) is \(version)" + ((latest["date"] as? String).map { ", released on \($0)." } ?? "."))
            }
            guard let found = await json("https://api.github.com/search/repositories", [("q", "\(name) in:name"), ("sort", "stars"), ("per_page", "3")]) as? [String: Any],
                  let project = (found["items"] as? [[String: Any]])?.first(where: { ($0["name"] as? String)?.lowercased() == slug })?["full_name"] as? String,
                  let release = await json("https://api.github.com/repos/\(project)/releases/latest") as? [String: Any],
                  let tag = release["tag_name"] as? String, let date = (release["published_at"] as? String)?.prefix(10) else { return [] }
            return document(name, "https://github.com/\(project)/releases", "The latest version of \(name) is \(tag), released on \(date) (from its project, \(project)).")
        case .searxng, .wikipedia, .stackOverflow, .mdn, .appleDocs: return []
        }
    }

    /// Mwmbl's hits, https only: its title and extract come as marked-up pieces.
    static func mwmbl(_ found: Any) -> [WebDocument] {
        func words(_ pieces: Any?) -> String {
            (pieces as? [[String: Any]] ?? []).compactMap { $0["value"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return (found as? [[String: Any]] ?? []).prefix(4).compactMap { hit in
            guard let url = (hit["url"] as? String).flatMap(URL.init(string:)), url.scheme == "https" else { return nil }
            return WebDocument(title: words(hit["title"]), url: url, text: words(hit["extract"]), source: .openWeb)
        }
    }

    static func forecast(_ sky: [String: Any]) -> String? {
        guard let now = sky["current"] as? [String: Any], let warm = now["temperature_2m"] as? Double, let days = sky["daily"] as? [String: Any],
              let dates = days["time"] as? [String], let high = days["temperature_2m_max"] as? [Double], let low = days["temperature_2m_min"] as? [Double],
              let rain = days["precipitation_probability_max"] as? [Int], [high.count, low.count, rain.count].allSatisfy({ $0 == dates.count }) else { return nil }
        let wet = (now["precipitation"] as? Double ?? 0) > 0 ? "raining" : "dry"
        return "Now: \(warm) °C and \(wet), humidity \(now["relative_humidity_2m"] as? Int ?? 0) %.\n"
            + dates.indices.map { "\($0 == 0 ? "Today, " : $0 == 1 ? "Tomorrow, " : "")\(dates[$0]): \(low[$0]) to \(high[$0]) °C, \(rain[$0]) % chance of rain" }.joined(separator: "\n")
    }

    static func definitions(_ found: [String: Any]) -> String {
        (found["en"] as? [[String: Any]] ?? []).prefix(3).compactMap { entry in
            let meanings = (entry["definitions"] as? [[String: Any]] ?? []).compactMap { $0["definition"] as? String }.map(HTMLText.readable).filter { !$0.isEmpty }.prefix(3)
            return meanings.isEmpty ? nil : "\(entry["partOfSpeech"] as? String ?? "Word"): \(meanings.joined(separator: " / "))"
        }.joined(separator: "\n")
    }
}
