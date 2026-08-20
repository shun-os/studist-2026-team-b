require "test_helper"
require "base64"

class ApiV1ManualsControllerTest < ActionDispatch::IntegrationTest
  test "画像がない場合は422を返す" do
    post "/api/v1/manuals/image_search"

    assert_response :unprocessable_entity
    assert_equal "画像が必要です", response.parsed_body["error"]
  end

  test "未対応の画像形式は422を返す" do
    post "/api/v1/manuals/image_annotate", params: {
      image_base64: Base64.strict_encode64("image"),
      image_media_type: "image/gif"
    }

    assert_response :unprocessable_entity
    assert_equal "対応していない画像形式です", response.parsed_body["error"]
  end

  test "不正なBase64は422を返す" do
    post "/api/v1/manuals/image_search", params: {
      image_base64: "not-valid-base64%%%",
      image_media_type: "image/png"
    }

    assert_response :unprocessable_entity
    assert_equal "画像データの形式が不正です", response.parsed_body["error"]
  end

  test "5MBを超える画像リクエストを拒否する" do
    oversized_base64 = "A" * (Api::V1::ManualsController::MAX_IMAGE_BASE64_BYTES + 1)

    post "/api/v1/manuals/image_annotate", params: {
      image_base64: oversized_base64,
      image_media_type: "image/jpeg"
    }

    assert_includes [400, 422], response.status
    if response.status == 422
      assert_equal "画像サイズが大きすぎます", response.parsed_body["error"]
    end
  end
end
