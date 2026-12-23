defmodule Expim.AnalystDiagnosticsTest do
  use ExpimWeb.ConnCase

  alias Expim.{Analysis, Analyst, Clock, Repo}
  alias Expim.Test.FakeApi

  defp sync! do
    Application.put_env(:expim, :analyst_sync, true)
  end

  test "attempt failures store and log a fixed code with the duration" do
    sync!()

    usage = "finish_reason=stop prompt_tokens=1 completion_tokens=1 total_tokens=2"

    cases = [
      {"error", "unavailable", "stage=http code=http_status http_status=500"},
      {"empty", "invalid", "stage=response code=empty_body"},
      {"empty_content", "invalid", "stage=response code=empty_content #{usage}"},
      {"whitespace_content", "invalid", "stage=response code=whitespace_content #{usage}"},
      {"truncated", "invalid", "stage=response code=truncated_json #{usage}"},
      {"finish_length", "invalid",
       "stage=response code=finish_length finish_reason=length prompt_tokens=11 completion_tokens=2048 total_tokens=2059"},
      {"invalid_json", "invalid", "stage=response code=invalid_json #{usage}"},
      {"non_object_json", "invalid", "stage=response code=non_object_json #{usage}"},
      {"invalid_envelope_json", "invalid", "stage=response code=invalid_envelope_json"},
      {"invalid_envelope", "invalid", "stage=response code=invalid_envelope"}
    ]

    for {mode, expected_status, expected} <- cases do
      Repo.delete_all(Analysis)
      FakeApi.reset()
      FakeApi.set_mode(%{"mode" => mode})

      {analysis, log} = failed_attempt()

      assert analysis.status == expected_status
      assert_error_line(analysis.error, expected)
      assert log =~ "analyst_failure #{analysis.error}"
      refute log =~ "upstream_error"
      refute log =~ "Продажи"
      assert FakeApi.count() == 1
    end
  end

  test "each rejected product has its own line with code, field and duration" do
    sync!()

    usage = "finish_reason=stop prompt_tokens=1 completion_tokens=1 total_tokens=2"
    vanilla = "product_id=black_vanilla"

    cases = [
      {"bad_verdict", "stage=forecast code=field_mismatch #{usage} #{vanilla} field=verdict"},
      {"bad_action_kind",
       "stage=forecast code=field_mismatch #{usage} #{vanilla} field=action_kind"},
      {"bad_number", "stage=validation code=number_in_text #{usage} #{vanilla} field=basis"},
      {"missing_field", "stage=structure code=missing_field #{usage} #{vanilla} field=basis"},
      {"empty_field", "stage=structure code=empty_field #{usage} #{vanilla} field=basis"},
      {"wrong_type", "stage=structure code=invalid_field_type #{usage} #{vanilla} field=basis"},
      {"missing_product",
       "stage=structure code=missing_product #{usage} #{vanilla} field=products"},
      {"duplicate_product",
       "stage=structure code=duplicate_product #{usage} #{vanilla} field=products"}
    ]

    for {mode, expected} <- cases do
      Repo.delete_all(Analysis)
      FakeApi.reset()
      FakeApi.set_mode(%{"mode" => mode})

      {analysis, log} = failed_attempt()

      assert analysis.status == "invalid"
      assert_error_line(analysis.error, expected)
      assert log =~ "analyst_failure #{analysis.error}"
      assert Map.keys(Analysis.result(analysis)) == ["bergamot", "white_musk"]
      refute log =~ "Продажи"
      refute log =~ "999"
    end

    Repo.delete_all(Analysis)
    FakeApi.reset()

    FakeApi.set_mode(%{
      "mode" => "text",
      "product" => "black_vanilla",
      "field" => "action",
      "text" => "Ускорьте поставку."
    })

    {analysis, _log} = failed_attempt()

    assert_error_line(
      analysis.error,
      "stage=validation code=order_advice #{usage} #{vanilla} field=action"
    )
  end

  test "two rejected products give two lines and a foreign product none" do
    sync!()
    FakeApi.set_mode(%{"mode" => "extra_product"})
    assert {:ok, %{analysis: %{status: "ready", error: nil}}} = Analyst.bootstrap()

    Repo.delete_all(Analysis)
    FakeApi.set_mode(%{"mode" => "bad_number", "product" => "black_vanilla,bergamot"})

    {analysis, log} = failed_attempt()

    assert [first, second] = String.split(analysis.error, "\n")
    assert first =~ "product_id=black_vanilla"
    assert second =~ "product_id=bergamot"
    assert log =~ "analyst_failure #{first}"
    assert log =~ "analyst_failure #{second}"
  end

  test "transport, disconnect and timeout diagnostics are fixed and safe" do
    sync!()
    FakeApi.set_mode(%{"mode" => "disconnect"})

    {analysis, log} = failed_attempt()

    assert analysis.status == "unavailable"

    assert analysis.error =~
             ~r/^stage=http code=(transport_error|client_exception) duration_ms=\d+$/

    assert log =~ "analyst_failure #{analysis.error}"

    Application.put_env(:expim, :api_timeout_ms, 250)
    on_exit(fn -> Application.put_env(:expim, :api_timeout_ms, 500) end)

    Repo.delete_all(Analysis)
    FakeApi.reset()
    FakeApi.set_mode(%{"mode" => "drip", "delay_ms" => 700})

    {analysis, log} = failed_attempt()

    assert analysis.status == "unavailable"
    assert_error_line(analysis.error, "stage=http code=timeout")
    assert log =~ "analyst_failure stage=http code=timeout duration_ms="
    wait_until(fn -> FakeApi.completed() >= 1 end, 2_000)
  end

  test "finish_reason length rejects even formally valid JSON" do
    sync!()
    FakeApi.reset()
    FakeApi.set_mode(%{"mode" => "finish_length"})

    {analysis, log} = failed_attempt()

    assert analysis.status == "invalid"
    assert analysis.result_json == nil
    assert log =~ "code=finish_length"
    assert log =~ "completion_tokens=2048"
  end

  test "an attempt interrupted by a restart keeps a safe code and duration" do
    Repo.insert!(%Analysis{
      id: Ecto.UUID.generate(),
      kind: "baseline",
      state_key: "interrupted-test",
      stocks_json: "{}",
      payload_json: "{}",
      status: "pending",
      requested_at: DateTime.add(Clock.now(), -2, :second)
    })

    Application.put_env(:expim, :api_key, nil)

    log = ExUnit.CaptureLog.capture_log(fn -> assert {:ok, _} = Analyst.bootstrap() end)

    interrupted = Repo.get_by!(Analysis, status: "interrupted")
    assert_error_line(interrupted.error, "stage=internal code=interrupted")
    assert log =~ "analyst_failure #{interrupted.error}"
  end

  test "diagnostics do not leak model text, prompt, key or raw transport details to logs, DB or pages" do
    sync!()
    Application.put_env(:expim, :api_key, "api_secret_marker_123")
    FakeApi.reset()

    FakeApi.set_mode(%{
      "mode" => "text",
      "product" => "black_vanilla",
      "text" => "СЕКРЕТНЫЙ ОТВЕТ 999"
    })

    {analysis, log} = failed_attempt()

    assert analysis.status == "invalid"

    for text <- [
          "api_secret_marker_123",
          "СЕКРЕТНЫЙ ОТВЕТ",
          "999",
          "аналитик товарных запасов"
        ] do
      refute log =~ text
      refute analysis.error =~ text
      refute analysis.result_json =~ text
    end

    {:ok, _summary, summary_html} = live(authed_conn(build_conn()), "/summary")
    {:ok, _product, product_html} = live(authed_conn(build_conn()), "/products/black_vanilla")

    assert product_html =~ "Не удалось подтвердить рекомендации по данным."

    for html <- [summary_html, product_html] do
      refute html =~ "api_secret_marker_123"
      refute html =~ "stage="
      refute html =~ "number_in_text"
      refute html =~ "СЕКРЕТНЫЙ ОТВЕТ"
    end
  end

  test "internal exception has a safe fixed code distinct from unknown and leaks no raw data" do
    id = Ecto.UUID.generate()

    Repo.insert!(%Analysis{
      id: id,
      kind: "baseline",
      state_key: "internal-error-test",
      stocks_json: "{}",
      payload_json: "SECRET_PAYLOAD_MARKER {bad json",
      status: "pending",
      requested_at: Clock.now()
    })

    log =
      ExUnit.CaptureLog.capture_log(fn ->
        assert :ok = Analyst.run(id)
      end)

    analysis = Repo.get!(Analysis, id)
    assert analysis.status == "unavailable"
    assert_error_line(analysis.error, "stage=internal code=exception")
    assert log =~ "analyst_failure stage=internal code=exception"
    refute analysis.error =~ "code=unknown"
    refute log =~ "code=unknown"
    refute analysis.error =~ "SECRET_PAYLOAD_MARKER"
    refute log =~ "SECRET_PAYLOAD_MARKER"
  end

  defp failed_attempt do
    log =
      ExUnit.CaptureLog.capture_log(fn ->
        assert {:ok, _} = Analyst.bootstrap()
      end)

    {Repo.one!(Analysis), log}
  end

  defp assert_error_line(error, expected) do
    assert error =~ Regex.compile!("^" <> Regex.escape(expected) <> " duration_ms=\\d+$")
  end
end
