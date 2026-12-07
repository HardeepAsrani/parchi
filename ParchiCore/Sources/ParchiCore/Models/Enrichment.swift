import Foundation

/// The legwork Parchi does behind an item, after it's saved: a drafted message
/// for a communication task, or links and a price for something to buy or book.
/// Look-up only: the user does the sending, buying and booking themselves.
public struct Enrichment: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// "Invite Brian to the party": draft the message, using saved items.
        case draft
        /// "Buy this from Amazon": find links and an approximate price.
        case lookup
    }

    public enum Status: String, Codable, Sendable {
        case pending
        case done
        case failed
    }

    public struct Link: Codable, Equatable, Sendable, Identifiable {
        public var title: String
        public var url: String
        /// Shown next to every link, so the user can see where it goes.
        public var domain: String
        public var id: String { url }

        public init(title: String, url: String, domain: String) {
            self.title = title
            self.url = url
            self.domain = domain
        }
    }

    public var kind: Kind
    public var status: Status
    /// A suggested message to copy. Placeholders like "[time?]" mark facts
    /// Parchi didn't have.
    public var draftText: String?
    /// The phone number or email of the person to contact, if saved.
    public var contact: String?
    /// The saved items the draft used ("Based on: …").
    public var relatedItemIds: [UUID]
    /// What a lookup identified, e.g. "Project Hail Mary by Andy Weir".
    public var identified: String?
    public var links: [Link]
    /// Approximate, e.g. "£8.99". Always shown with `checkedAt`.
    public var price: String?
    public var priceSource: String?
    public var checkedAt: Date?
    public var failureReason: String?

    public init(
        kind: Kind, status: Status = .pending, draftText: String? = nil, contact: String? = nil,
        relatedItemIds: [UUID] = [], identified: String? = nil, links: [Link] = [], price: String? = nil,
        priceSource: String? = nil, checkedAt: Date? = nil, failureReason: String? = nil
    ) {
        self.kind = kind
        self.status = status
        self.draftText = draftText
        self.contact = contact
        self.relatedItemIds = relatedItemIds
        self.identified = identified
        self.links = links
        self.price = price
        self.priceSource = priceSource
        self.checkedAt = checkedAt
        self.failureReason = failureReason
    }
}

/// Amazon search links. They need no API access and never break: a search for
/// the title and author always finds the product.
public enum AmazonLink {
    /// Amazon's site for a country (its two-letter region code).
    public static func domain(forRegion region: String?) -> String {
        let sites: [String: String] = [
            "GB": "amazon.co.uk", "IN": "amazon.in", "US": "amazon.com", "CA": "amazon.ca", "DE": "amazon.de",
            "FR": "amazon.fr", "IT": "amazon.it", "ES": "amazon.es", "NL": "amazon.nl", "SE": "amazon.se",
            "PL": "amazon.pl", "BE": "amazon.com.be", "IE": "amazon.co.uk", "JP": "amazon.co.jp",
            "AU": "amazon.com.au", "SG": "amazon.sg", "AE": "amazon.ae", "SA": "amazon.sa",
            "BR": "amazon.com.br", "MX": "amazon.com.mx", "TR": "amazon.com.tr", "EG": "amazon.eg",
        ]
        return sites[region?.uppercased() ?? ""] ?? "amazon.com"
    }

    public static func search(_ query: String, region: String?) -> Enrichment.Link? {
        let domain = domain(forRegion: region)
        var components = URLComponents()
        components.scheme = "https"
        components.host = "www." + domain
        components.path = "/s"
        components.queryItems = [URLQueryItem(name: "k", value: query)]
        guard let url = components.url else { return nil }
        return Enrichment.Link(title: "Search Amazon for “\(query)”", url: url.absoluteString, domain: domain)
    }
}
