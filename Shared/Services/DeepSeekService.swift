import Foundation

struct RecognizedProduct {
    let name: String
    let calories: Double
    let protein: Double
    let fat: Double
    let carbs: Double
}

final class DeepSeekService {
    static let shared = DeepSeekService()
    private init() {}

    private let baseURL = "https://api.deepseek.com/v1/chat/completions"

    func recognize(_ text: String, apiKey: String) async throws -> RecognizedProduct {
        let systemPrompt = """
        Ты — нутрициолог. Для указанного продукта/блюда верни ТОЛЬКО JSON без markdown:
        {"name":"...","calories":0,"protein":0,"fat":0,"carbs":0}
        Все значения КБЖУ — на 100 грамм. name — нормализованное русское название.
        """

        let body: [String: Any] = [
            "model": "deepseek-chat",
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": text]
            ],
            "max_tokens": 200,
            "temperature": 0.1
        ]

        var request = URLRequest(url: URL(string: baseURL)!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.timeoutInterval = 20

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }

        let json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        let content = ((json["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any])?["content"] as? String ?? ""

        let cleaned = content
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard let jsonData = cleaned.data(using: .utf8),
              let result = try JSONSerialization.jsonObject(with: jsonData) as? [String: Any]
        else { throw URLError(.cannotParseResponse) }

        return RecognizedProduct(
            name:     result["name"] as? String ?? text,
            calories: (result["calories"] as? Double) ?? (result["calories"] as? Int).map(Double.init) ?? 0,
            protein:  (result["protein"]  as? Double) ?? (result["protein"]  as? Int).map(Double.init) ?? 0,
            fat:      (result["fat"]      as? Double) ?? (result["fat"]      as? Int).map(Double.init) ?? 0,
            carbs:    (result["carbs"]    as? Double) ?? (result["carbs"]    as? Int).map(Double.init) ?? 0
        )
    }
}
