import Foundation

enum Media {
  static func isImageRequest(_ text: String) -> Bool {
    let v = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    let triggers = [
      "нарисуй", "нарисовать", "сгенерируй изображение", "сгенерируй картинку", "сгенерируй фото",
      "создай изображение", "создай картинку", "создай фото", "сделай картинку", "сделай фото",
      "draw ", "paint ", "generate an image", "generate a picture", "create an image",
      "create a picture", "make an image",
    ]
    return triggers.contains { v.hasPrefix($0) } || v.hasPrefix("/image ")
  }
  static func imageChoice(_ c: Choice) -> Choice? {
    if c.account.brand.agent { return c }
    if c.account.brand == .google {
      return Choice(
        account: c.account, model: c.model.contains("-image") ? c.model : "gemini-3.1-flash-image")
    }
    if c.account.brand == .open { return Choice(account: c.account, model: "gpt-image-1.5") }
    return nil
  }
  static func generateImage(_ c: Choice, prompt: Prompt) async throws -> Data {
    if c.account.brand == .open {
      let key = try Vault.read(c.account.id)
      guard !key.isEmpty else { throw Issue.message("API key") }
      var req = URLRequest(
        url: URL(string: "https://api.openai.com/v1/images/generations")!, timeoutInterval: 420)
      req.httpMethod = "POST"
      req.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
      req.setValue("application/json", forHTTPHeaderField: "Content-Type")
      req.httpBody = try JSONSerialization.data(withJSONObject: [
        "model": c.model, "prompt": prompt.transcript, "size": "1024x1024",
      ])
      let (bytes, response) = try await API.shared.data(for: req)
      guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
        throw Issue.message("OpenAI image request failed")
      }
      guard let value = (try object(bytes)["data"] as? [JSON])?.first?["b64_json"] as? String,
        let image = Data(base64Encoded: value)
      else { throw Issue.message("No image returned") }
      return image
    }
    if c.account.brand == .google {
      return try await generate(
        c, prompt: prompt.transcript, video: false,
        reference: prompt.history.last?.files.first(where: { $0.image }))
    }
    return try await generate(c, prompt: prompt.transcript, video: false, counter: prompt.counter)
  }
  static func generate(
    _ c: Choice, prompt: String, video: Bool, reference: Attachment? = nil,
    counter: UsageCounter = UsageCounter()
  )
    async throws -> Data
  {
    if c.account.brand.agent {
      var output: Data?
      let p = Prompt(
        history: [Message(user: true, text: prompt)],
        instructions:
          "Generate one image using the built-in image generation tool only. No shell, browsing or reading files. Return the image, not instructions.",
        counter: counter
      )
      if c.account.brand == .codex {
        _ = try await Agent().codex(c.account, (c.model, p), "", { _ in }, image: { output = $0 })
      } else {
        try await Agent().agyImage(c, p) { output = $0 }
      }
      guard let output else {
        throw Issue.message(
          isRussian
            ? "CLI не вернул изображение. Проверьте доступ модели к генерации или выберите Gemini API."
            : "No image returned. Check CLI tool availability or select Gemini API.")
      }
      return output
    }
    guard c.account.brand == .google else { throw Issue.message("No models available") }
    let key = try Vault.read(c.account.id)
    guard !key.isEmpty else { throw Issue.message("API key") }
    let route = video ? "interactions" : "models/" + c.model + ":generateContent"
    var req = URLRequest(
      url: URL(string: "https://generativelanguage.googleapis.com/v1beta/" + route)!,
      timeoutInterval: 420)
    req.httpMethod = "POST"
    req.setValue(key, forHTTPHeaderField: "x-goog-api-key")
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    var parts: [JSON] = [["text": prompt]]
    if !video, let reference, reference.image {
      let mime =
        reference.name.lowercased().hasSuffix(".jpg")
          || reference.name.lowercased().hasSuffix(".jpeg") ? "image/jpeg" : "image/png"
      parts.append(["inlineData": ["mimeType": mime, "data": reference.body]])
    }
    let body: JSON =
      video
      ? ["model": c.model, "input": prompt]
      : [
        "contents": [["parts": parts]],
        "generationConfig": ["responseModalities": ["IMAGE"]],
      ]
    req.httpBody = try JSONSerialization.data(withJSONObject: body)
    let (bytes, response) = try await API.shared.data(for: req)
    guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
      throw Issue.message(
        "Gemini · HTTP " + String((response as? HTTPURLResponse)?.statusCode ?? 0))
    }
    return try decode(object(bytes), video: video)
  }
  static func decode(_ json: JSON, video: Bool) throws -> Data {
    if video {
      for step in (json["steps"] as? [JSON] ?? []).reversed()
      where step["type"] as? String != "user_input" {
        for part in step["content"] as? [JSON] ?? [] where part["type"] as? String == "video" {
          if let value = part["data"] as? String, let data = Data(base64Encoded: value) {
            return data
          }
        }
      }
    } else if let content = (json["candidates"] as? [JSON])?.first?["content"] as? JSON {
      for part in content["parts"] as? [JSON] ?? [] {
        if let blob = part["inlineData"] as? JSON, let value = blob["data"] as? String,
          let data = Data(base64Encoded: value)
        {
          return data
        }
      }
    }
    throw Issue.message(isRussian ? "Gemini не вернул файл" : "No file returned by Gemini")
  }
}
