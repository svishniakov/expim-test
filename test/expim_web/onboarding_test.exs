defmodule ExpimWeb.OnboardingTest do
  use ExpimWeb.ConnCase

  alias Expim.Analyst
  alias Expim.Test.FakeApi

  defp prepare_baseline! do
    Application.put_env(:expim, :analyst_sync, true)
    assert {:ok, %{analysis: analysis}} = Analyst.bootstrap()
    FakeApi.reset()
    analysis
  end

  test "guide page requires authentication" do
    conn = get(build_conn(), "/guide")
    assert redirected_to(conn) == "/login"
  end

  test "authenticated user can open the onboarding HTML presentation without provider leaks" do
    prepare_baseline!()
    conn = get(authed_conn(build_conn()), "/guide")

    assert conn.status == 200
    assert List.first(get_resp_header(conn, "content-type")) =~ "text/html"

    html = response(conn, 200)
    assert html =~ "EXPIM Control"
    assert html =~ "Белый мускус"
    assert html =~ "Чёрная ваниль"
    assert html =~ "Бергамот"
    assert html =~ "Маршрут проверки"
    assert html =~ "ИИ-аналитик"
    refute html =~ "ИИ аналитик"
    refute html =~ "DeepSeek"
    refute html =~ "Flash"
    refute html =~ "deepseek-flash"
    assert FakeApi.count() == 0
  end

  test "login shows onboarding pointer to the guide button and dismissal persists in session" do
    prepare_baseline!()

    conn = login_conn(build_conn())
    assert redirected_to(conn) == "/summary"

    {:ok, view, html} = live(recycle(conn), "/summary")
    assert html =~ "О решении"
    assert has_element?(view, "#guide.guide-spotlight")
    assert has_element?(view, "#onboarding-hint")
    assert has_element?(view, ~s(#onboarding-open[href="/guide"]))
    refute has_element?(view, ~s(#onboarding-open[target="_blank"]))
    refute has_element?(view, ~s(#guide[target="_blank"]))

    view |> element("#onboarding-dismiss") |> render_click()
    refute has_element?(view, "#onboarding-hint")
    refute has_element?(view, "#guide.guide-spotlight")

    {:ok, reloaded, _html} = live(recycle(conn), "/summary")
    refute has_element?(reloaded, "#onboarding-hint")
    assert has_element?(reloaded, ~s(#guide[href="/guide"]))
    assert FakeApi.count() == 0
  end

  test "fresh login after logout shows onboarding hint again" do
    prepare_baseline!()

    first_conn = login_conn(build_conn())
    {:ok, view, _html} = live(recycle(first_conn), "/summary")
    assert has_element?(view, "#onboarding-hint")
    view |> element("#onboarding-dismiss") |> render_click()
    refute has_element?(view, "#onboarding-hint")

    get(recycle(first_conn), "/logout")

    second_conn = login_conn(build_conn())
    {:ok, second_view, _html} = live(recycle(second_conn), "/summary")
    assert has_element?(second_view, "#onboarding-hint")
  end

  test "guide link is available in the header on all authenticated screens" do
    prepare_baseline!()

    for path <- ["/summary", "/products/white_musk", "/settings"] do
      {:ok, view, _html} = live(authed_conn(build_conn()), path)
      assert has_element?(view, ~s(#guide[href="/guide"]))
      refute has_element?(view, ~s(#guide[target="_blank"]))
    end
  end

  test "opening guide in the same tab dismisses onboarding before returning to summary" do
    prepare_baseline!()

    conn = login_conn(build_conn())
    {:ok, view, _html} = live(recycle(conn), "/summary")
    assert has_element?(view, "#onboarding-hint")

    guide_conn = get(recycle(conn), "/guide")
    assert guide_conn.status == 200

    {:ok, returned_view, _html} = live(recycle(guide_conn), "/summary")
    refute has_element?(returned_view, "#onboarding-hint")
    refute has_element?(returned_view, "#guide.guide-spotlight")
  end
end
