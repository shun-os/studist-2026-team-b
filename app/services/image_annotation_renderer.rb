require "json"
require "open3"
require "tmpdir"
require "securerandom"

class ImageAnnotationRenderer
  class RenderError < StandardError; end

  def initialize(image_path:, annotations:)
    @image_path = image_path
    @annotations = Array(annotations)
  end

  def call
    script_path = Rails.root.join("scripts/annotate-image.mjs")
    raise RenderError, "画像描画スクリプトが見つかりません" unless File.exist?(script_path)
    raise RenderError, "元画像が見つかりません" unless File.exist?(@image_path)

    Dir.mktmpdir("image-annotate-") do |dir|
      json_path = File.join(dir, "annotations.json")
      output_path = File.join(dir, "annotated.jpg")
      File.write(json_path, JSON.generate(@annotations))

      stdout, stderr, status = Open3.capture3(
        "node",
        script_path.to_s,
        @image_path,
        json_path,
        output_path
      )

      unless status.success? && File.exist?(output_path)
        message = stderr.to_s.strip.presence || stdout.to_s.strip.presence || "画像への注釈描画に失敗しました"
        raise RenderError, message
      end

      File.binread(output_path)
    end
  end
end
