require "test_helper"

class AnthropicModelConfigurationTest < ActiveSupport::TestCase
  test "環境変数のモデルを優先する" do
    previous_model = ENV["ANTHROPIC_MODEL"]
    ENV["ANTHROPIC_MODEL"] = "configured-model"

    assert_equal "configured-model", AnthropicModelConfiguration.model
  ensure
    ENV["ANTHROPIC_MODEL"] = previous_model
  end

  test "環境変数が空ならデフォルトモデルを返す" do
    previous_model = ENV["ANTHROPIC_MODEL"]
    ENV["ANTHROPIC_MODEL"] = " "

    assert_equal AnthropicModelConfiguration::DEFAULT_MODEL, AnthropicModelConfiguration.model
  ensure
    ENV["ANTHROPIC_MODEL"] = previous_model
  end
end
