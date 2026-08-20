require "json"
require "open3"

class LocalVectorSearch
  class SearchError < StandardError; end

  def initialize(query:, manuals:)
    @query = query.to_s.strip
    @manuals = manuals
  end

  def call
    raise SearchError, "検索語を入力してください" if @query.blank?
    return [] if @manuals.empty?

    stdout, stderr, status = Open3.capture3(
      "node",
      Rails.root.join("scripts/local-vector-search.mjs").to_s,
      stdin_data: JSON.generate(query: @query, documents: @manuals.map { |manual| document_for(manual) })
    )
    unless status.success?
      Rails.logger.error("Local vector search failed: #{stderr.presence || stdout}")
      raise SearchError, "ベクトル検索を利用できません。しばらくしてからもう一度お試しください。"
    end

    JSON.parse(stdout).fetch("results").first(3).filter_map do |result|
      manual = @manuals[result.fetch("index")]
      { manual: manual, score: result.fetch("score") } if manual
    end
  rescue JSON::ParserError, KeyError, SystemCallError => e
    Rails.logger.error("Local vector search failed: #{e.class}: #{e.message}")
    raise SearchError, "ベクトル検索を利用できません。しばらくしてからもう一度お試しください。"
  end

  private

  def document_for(manual)
    steps = manual.steps.map { |step| "#{step.title}\n#{step.description}" }.join("\n")
    tags = manual.tags.map(&:name).join(", ")
    ["タイトル: #{manual.title}", "概要: #{manual.description}", "タグ: #{tags}", "手順:\n#{steps}"].join("\n\n")
  end
end
