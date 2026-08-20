require "base64"
require "open3"
require "tmpdir"

class ImageSize
  class << self
    def from_base64(data, media_type: "image/jpeg")
      bytes = decode(data)
      return nil if bytes.blank?

      ext = media_type.to_s.include?("png") ? ".png" : ".jpg"
      Dir.mktmpdir("image-size-") do |dir|
        path = File.join(dir, "source#{ext}")
        File.binwrite(path, bytes)
        from_path(path) || from_bytes(bytes)
      end
    end

    def from_path(path)
      script = Rails.root.join("scripts/image-size.mjs").to_s
      return from_bytes(File.binread(path)) unless File.exist?(script)

      stdout, _stderr, status = Open3.capture3("node", script, path)
      return nil unless status.success?

      width, height = stdout.to_s.strip.split.map(&:to_i)
      return nil unless width.positive? && height.positive?

      { width: width, height: height }
    end

    def prepare(input_path, output_path)
      script = Rails.root.join("scripts/prepare-image.mjs").to_s
      raise ArgumentError, "画像正規化スクリプトがありません" unless File.exist?(script)

      stdout, stderr, status = Open3.capture3("node", script, input_path, output_path)
      unless status.success? && File.exist?(output_path)
        raise ArgumentError, stderr.to_s.strip.presence || "画像の正規化に失敗しました"
      end

      width, height = stdout.to_s.strip.split.map(&:to_i)
      raise ArgumentError, "正規化後の画像サイズを取得できませんでした" unless width.positive? && height.positive?

      { width: width, height: height }
    end

    def overlay_grid(input_path, output_path)
      script = Rails.root.join("scripts/grid-image.mjs").to_s
      raise ArgumentError, "格子描画スクリプトがありません" unless File.exist?(script)

      stdout, stderr, status = Open3.capture3("node", script, input_path, output_path)
      unless status.success? && File.exist?(output_path)
        raise ArgumentError, stderr.to_s.strip.presence || stdout.to_s.strip.presence || "格子の描画に失敗しました"
      end

      true
    end

    def from_bytes(bytes)
      return png_size(bytes) if bytes.start_with?("\x89PNG".b)
      return jpeg_size(bytes) if bytes.start_with?("\xFF\xD8".b)

      nil
    end

    private

    def decode(data)
      raw = data.to_s
      raw = raw.split(",", 2).last if raw.start_with?("data:")
      Base64.decode64(raw)
    end

    def png_size(bytes)
      return nil if bytes.bytesize < 24

      width, height = bytes[16, 8].unpack("NN")
      return nil unless width.positive? && height.positive?

      { width: width, height: height }
    end

    def jpeg_size(bytes)
      index = 2
      while index < bytes.bytesize - 8
        break unless bytes.getbyte(index) == 0xFF

        marker = bytes.getbyte(index + 1)
        if [0xC0, 0xC1, 0xC2].include?(marker)
          height, width = bytes[index + 5, 4].unpack("nn")
          return nil unless width.positive? && height.positive?

          return { width: width, height: height }
        end

        length = bytes[index + 2, 2].unpack1("n")
        break if length.nil? || length < 2

        index += 2 + length
      end

      nil
    end
  end
end
