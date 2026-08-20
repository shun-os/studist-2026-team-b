module AnthropicModelConfiguration
  DEFAULT_MODEL = "claude-sonnet-4-6"

  def self.model
    ENV["ANTHROPIC_MODEL"].to_s.strip.presence || DEFAULT_MODEL
  end
end
