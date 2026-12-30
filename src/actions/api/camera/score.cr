require "base64"
require "http/client"
require "json"
require "uri"

class Api::Camera::Score < ApiAction
  # Allow requests with an API key instead of user auth token
  include Api::Auth::SkipRequireAuthToken

  post "/api/camera/score" do
    api_key = ENV["CAMERA_API_KEY"]?
    provided_key = context.request.headers["X-Camera-Key"]? || param_from_body("api_key")

    if api_key.nil? || api_key.empty? || provided_key != api_key
      json({error: "Unauthorized"}, status: 401)
    else
      game_id = param_from_body("game_id")
      image_data = param_from_body("image_data")

      if game_id.nil? || image_data.nil?
        json({error: "Missing game_id or image_data"}, status: 400)
      else
        game = begin
          GameQuery.find(game_id.to_i64)
        rescue Avram::RecordNotFoundError
          nil
        rescue ArgumentError
          nil
        end

        if game.nil?
          json({error: "Game not found or invalid game_id"}, status: 404)
        else
          # Call Gemini Vision API to extract scores from the image
          scores = extract_scores_from_image(image_data)

          if scores
            SaveGame.update!(game,
              team_a_score: scores[:team_a_score],
              team_b_score: scores[:team_b_score],
              current_end: scores[:current_end],
              final: scores[:final]
            )

            json({
              status:       "updated",
              game_id:      game.id,
              team_a_score: scores[:team_a_score],
              team_b_score: scores[:team_b_score],
              current_end:  scores[:current_end],
              final:        scores[:final],
            })
          else
            json({status: "no_scores_detected", game_id: game.id})
          end
        end
      end
    end
  end

  @cached_body : Hash(String, JSON::Any)? = nil

  private def parsed_body : Hash(String, JSON::Any)
    @cached_body ||= begin
      body = context.request.body.try(&.gets_to_end)
      if body && !body.empty?
        JSON.parse(body).as_h? || {} of String => JSON::Any
      else
        {} of String => JSON::Any
      end
    rescue
      {} of String => JSON::Any
    end
  end

  private def param_from_body(key : String) : String?
    val = params.get?(key)
    return val if val

    parsed_body[key]?.try do |v|
      v.as_s? || v.as_i64?.try(&.to_s)
    end
  end

  private def extract_scores_from_image(image_data : String) : NamedTuple(team_a_score: Int16, team_b_score: Int16, current_end: Int16, final: Bool)?
    api_key = ENV["GEMINI_API_KEY"]?
    return nil if api_key.nil?

    model = ENV["GEMINI_MODEL"]? || "gemini-2.5-flash"

    # Build the Gemini API request
    uri = URI.parse("https://generativelanguage.googleapis.com/v1beta/models/#{model}:generateContent")

    prompt = <<-PROMPT
    Analyze this curling scoreboard image. Extract the following information:
    - Team A score (the team listed first/on top/on left)
    - Team B score (the team listed second/on bottom/on right)
    - Current end number
    - Whether the game is final/complete

    Respond ONLY with JSON in this exact format, no other text:
    {"team_a_score": 0, "team_b_score": 0, "current_end": 1, "final": false}

    If you cannot determine scores from the image, respond with: {"error": "cannot_detect"}
    PROMPT

    # Determine if image_data is a URL or base64
    encoded_image = if image_data.starts_with?("http")
                      fetch_image_as_base64(image_data)
                    else
                      image_data
                    end

    return nil if encoded_image.nil?

    body = {
      contents: [{
        parts: [
          {text: prompt},
          {inline_data: {mime_type: "image/jpeg", data: encoded_image}},
        ],
      }],
    }

    headers = HTTP::Headers{
      "Content-Type"   => "application/json",
      "x-goog-api-key" => api_key,
    }
    response = HTTP::Client.post(uri.to_s, headers: headers, body: body.to_json)

    if response.status_code == 200
      result = JSON.parse(response.body)
      text = result.dig("candidates", 0, "content", "parts", 0, "text").as_s

      # Extract JSON from the response
      json_match = text.match(/\{[^}]+\}/)
      if json_match
        parsed = JSON.parse(json_match[0])
        if parsed["error"]?
          nil
        else
          {
            team_a_score: parsed["team_a_score"].as_i.to_i16,
            team_b_score: parsed["team_b_score"].as_i.to_i16,
            current_end:  parsed["current_end"].as_i.to_i16,
            final:        parsed["final"].as_bool,
          }
        end
      end
    end
  rescue ex
    Log.error { "Gemini Vision API error: #{ex.message}" }
    nil
  end

  ALLOWED_IMAGE_HOSTS = ["i.imgur.com", "imgur.com", "upload.wikimedia.org"]

  private def fetch_image_as_base64(url : String) : String?
    parsed = URI.parse(url)
    # Only allow HTTPS to prevent SSRF against internal services
    unless parsed.scheme == "https"
      Log.warn { "Rejected non-HTTPS image URL: #{url}" }
      return nil
    end

    host = parsed.host.to_s.downcase.strip
    # Enforce allowlist — only fetch images from known public hosts
    unless ALLOWED_IMAGE_HOSTS.includes?(host)
      Log.warn { "Rejected image URL from non-allowed host '#{host}': #{url}" }
      return nil
    end

    # Resolve DNS and block private/loopback/link-local IPs to prevent DNS rebinding
    begin
      addrs = Socket::Addrinfo.resolve(host, "https", type: Socket::Type::STREAM)
      addrs.each do |addr|
        ip_str = addr.ip_address.to_s
        if private_or_internal_ip?(ip_str)
          Log.warn { "Rejected image URL: host '#{host}' resolves to private/internal IP #{ip_str}" }
          return nil
        end
      end
    rescue ex
      Log.error { "DNS resolution failed for image host '#{host}': #{ex.message}" }
      return nil
    end

    response = HTTP::Client.get(url)
    if response.status_code == 200 && response.body.bytesize < 10_000_000
      Base64.strict_encode(response.body)
    else
      Log.warn { "Image fetch failed or too large: status=#{response.status_code} size=#{response.body.bytesize}" }
      nil
    end
  rescue ex
    Log.error { "Image fetch error: #{ex.message}" }
    nil
  end

  private def private_or_internal_ip?(ip_str : String) : Bool
    # Normalize: strip brackets from IPv6
    clean = ip_str.gsub(/[\[\]]/, "").downcase

    # IPv4 private/loopback/link-local ranges
    return true if clean.starts_with?("127.")
    return true if clean.starts_with?("10.")
    return true if clean.starts_with?("192.168.")
    return true if clean.starts_with?("169.254.")
    return true if clean == "0.0.0.0"
    # 172.16.0.0/12
    if clean.starts_with?("172.")
      parts = clean.split(".")
      if parts.size >= 2
        second = parts[1].to_i rescue 0
        return true if second >= 16 && second <= 31
      end
    end

    # IPv6 loopback and private ranges
    return true if clean == "::1"
    return true if clean == "::0" || clean == "::"
    return true if clean.starts_with?("fc") || clean.starts_with?("fd") # ULA
    return true if clean.starts_with?("fe80")                           # link-local
    return true if clean.starts_with?("fdaa")                           # Fly.io internal

    # IPv4-mapped IPv6 (::ffff:A.B.C.D)
    if clean.starts_with?("::ffff:")
      v4_part = clean.sub("::ffff:", "")
      return private_or_internal_ip?(v4_part)
    end

    false
  end
end
