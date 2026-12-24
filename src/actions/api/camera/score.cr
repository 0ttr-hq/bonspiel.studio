require "base64"
require "http/client"
require "json"
require "uri"

class Api::Camera::Score < ApiAction
  # Allow requests with an API key instead of user auth token
  include Api::Auth::SkipRequireAuthToken

  post "/api/camera/score" do
    api_key = ENV["CAMERA_API_KEY"]?
    provided_key = context.request.headers["X-Camera-Key"]? || param_value("api_key")

    if api_key.nil? || api_key.empty? || provided_key != api_key
      json({error: "Unauthorized"}, status: 401)
    else
      game_id = param_value("game_id")
      image_data = param_value("image_data")

      if game_id.nil? || image_data.nil?
        json({error: "Missing game_id or image_data"}, status: 400)
      else
        game = GameQuery.find(game_id)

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

  private def param_value(key : String) : String?
    params.get?(key) || json_param(key)
  end

  private def json_param(key : String) : String?
    body = context.request.body.try(&.gets_to_end)
    return nil if body.nil? || body.empty?

    JSON.parse(body).as_h?.try(&.[key]?).try do |val|
      val.as_s? || val.as_i64?.try(&.to_s)
    end
  rescue
    nil
  end

  private def extract_scores_from_image(image_data : String) : NamedTuple(team_a_score: Int16, team_b_score: Int16, current_end: Int16, final: Bool)?
    api_key = ENV["GEMINI_API_KEY"]?
    return nil if api_key.nil?

    # Build the Gemini API request
    uri = URI.parse("https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent?key=#{api_key}")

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
    encoded_image = image_data.starts_with?("http") ? fetch_image_as_base64(image_data) : image_data

    body = {
      contents: [{
        parts: [
          {text: prompt},
          {inline_data: {mime_type: "image/jpeg", data: encoded_image}},
        ],
      }],
    }

    headers = HTTP::Headers{"Content-Type" => "application/json"}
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

  private def fetch_image_as_base64(url : String) : String
    response = HTTP::Client.get(url)
    Base64.strict_encode(response.body)
  end
end
