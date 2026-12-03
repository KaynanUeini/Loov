require "test_helper"

class PaginasControllerTest < ActionDispatch::IntegrationTest
  test "sobre abre sem login e conta a história" do
    get sobre_path
    assert_response :success
    assert_select "h1", /Ninguém devia esperar/
    assert_select "a[href=?]", sobre_path
  end
end
