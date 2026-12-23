defmodule Expim.AnalystDiagnosticsTest do
  use ExpimWeb.ConnCase

  alias Expim.{Analysis, Analyst, Clock, Repo}
  alias Expim.Test.FakeApi

  defp sync! do
    Application.put_env(:expim, :analyst_sync, true)
  end

  test "structured failure diagnostics are stored and logged by stage with fixed codes" do
    sync!()

    cases = [
      {"error", "unavailable", "stage=http code=http_status http_status=500"},
      {"empty", "invalid", "stage=response code=empty_body"},
      {"empty_content", "invalid",
       "stage=response code=empty_content finish_reason=stop prompt_tokens=1 completion_tokens=1 total_tokens=2"},
      {"whitespace_content", "invalid",
       "stage=response code=whitespace_content finish_reason=stop prompt_tokens=1 completion_tokens=1 total_tokens=2"},
      {"truncated", "invalid",
       "stage=response code=truncated_json finish_reason=stop prompt_tokens=1 completion_tokens=1 total_tokens=2"},
      {"finish_length", "invalid",
       "stage=response code=finish_length finish_reason=length prompt_tokens=11 completion_tokens=8192 total_tokens=8203"},
      {"invalid_json", "invalid",
       "stage=response code=invalid_json finish_reason=stop prompt_tokens=1 completion_tokens=1 total_tokens=2"},
      {"non_object_json", "invalid",
       "stage=response code=non_object_json finish_reason=stop prompt_tokens=1 completion_tokens=1 total_tokens=2"},
      {"invalid_envelope_json", "invalid", "stage=response code=invalid_envelope_json"},
      {"invalid_envelope", "invalid", "stage=response code=invalid_envelope"},
      {"bad_verdict", "invalid",
       "stage=forecast code=field_mismatch finish_reason=stop prompt_tokens=1 completion_tokens=1 total_tokens=2 product_id=white_musk field=verdict"},
      {"incomplete", "invalid",
       "stage=structure code=product_count finish_reason=stop prompt_tokens=1 completion_tokens=1 total_tokens=2 field=products"},
      {"bad_number", "invalid",
       "stage=validation code=bad_number finish_reason=stop prompt_tokens=1 completion_tokens=1 total_tokens=2 product_id=white_musk field=basis"},
      {"bad_date", "invalid",
       "stage=validation code=bad_date finish_reason=stop prompt_tokens=1 completion_tokens=1 total_tokens=2 product_id=white_musk field=basis"}
    ]

    for {mode, expected_status, expected} <- cases do
      Repo.delete_all(Analysis)
      FakeApi.reset()
      FakeApi.set_mode(%{"mode" => mode})

      log =
        ExUnit.CaptureLog.capture_log(fn ->
          assert {:ok, %{analysis: analysis}} = Analyst.bootstrap()
          assert analysis.status == expected_status
        end)

      analysis = Repo.one(Analysis)
      assert analysis.status == expected_status
      assert analysis.error == expected
      assert log =~ "analyst_failure #{expected}"
      refute log =~ "upstream_error"
      refute log =~ "Продажи растут"
      refute analysis.error =~ "Продажи растут"
      assert FakeApi.count() == 1
    end
  end

  test "transport, disconnect and timeout diagnostics are fixed and safe" do
    sync!()

    Repo.delete_all(Analysis)
    FakeApi.reset()
    FakeApi.set_mode(%{"mode" => "disconnect"})

    log =
      ExUnit.CaptureLog.capture_log(fn ->
        assert {:ok, %{analysis: analysis}} = Analyst.bootstrap()
        assert analysis.status == "unavailable"
      end)

    analysis = Repo.one(Analysis)

    assert analysis.error in [
             "stage=http code=transport_error",
             "stage=http code=client_exception"
           ]

    assert log =~ "analyst_failure #{analysis.error}"

    Application.put_env(:expim, :api_timeout_ms, 250)
    on_exit(fn -> Application.put_env(:expim, :api_timeout_ms, 500) end)

    Repo.delete_all(Analysis)
    FakeApi.reset()
    FakeApi.set_mode(%{"mode" => "drip", "delay_ms" => 700})

    log =
      ExUnit.CaptureLog.capture_log(fn ->
        assert {:ok, %{analysis: analysis}} = Analyst.bootstrap()
        assert analysis.status == "unavailable"
      end)

    analysis = Repo.one(Analysis)
    assert analysis.error == "stage=http code=timeout"
    assert log =~ "analyst_failure stage=http code=timeout"
    wait_until(fn -> FakeApi.completed() >= 1 end, 2_000)
  end

  test "finish_reason length rejects even formally valid JSON" do
    sync!()
    FakeApi.reset()
    FakeApi.set_mode(%{"mode" => "finish_length"})

    log =
      ExUnit.CaptureLog.capture_log(fn ->
        assert {:ok, %{analysis: analysis}} = Analyst.bootstrap()
        assert analysis.status == "invalid"
      end)

    analysis = Repo.one(Analysis)

    assert analysis.error ==
             "stage=response code=finish_length finish_reason=length prompt_tokens=11 completion_tokens=8192 total_tokens=8203"

    assert log =~ "code=finish_length"
    assert log =~ "completion_tokens=8192"
  end

  test "diagnostics do not leak model text, prompt, key or raw transport details to logs, DB or pages" do
    sync!()
    Application.put_env(:expim, :api_key, "api_secret_marker_123")
    FakeApi.reset()
    FakeApi.set_mode(%{"mode" => "bad_verdict"})

    log =
      ExUnit.CaptureLog.capture_log(fn ->
        assert {:ok, %{analysis: analysis}} = Analyst.bootstrap()
        assert analysis.status == "invalid"
      end)

    analysis = Repo.one(Analysis)

    assert analysis.error ==
             "stage=forecast code=field_mismatch finish_reason=stop prompt_tokens=1 completion_tokens=1 total_tokens=2 product_id=white_musk field=verdict"

    for text <- [
          "api_secret_marker_123",
          "Продажи растут",
          "Узнайте сегодня",
          "Пока перенос не подтверждён",
          "Есть риск дефицита",
          "upstream_error"
        ] do
      refute log =~ text
      refute analysis.error =~ text
    end

    {:ok, _summary, summary_html} = live(authed_conn(build_conn()), "/summary")
    {:ok, _product, product_html} = live(authed_conn(build_conn()), "/products/white_musk")

    for html <- [summary_html, product_html] do
      assert html =~ "Не удалось подтвердить рекомендации по данным."
      refute html =~ "api_secret_marker_123"
      refute html =~ "stage="
      refute html =~ "field_mismatch"
      refute html =~ "Продажи растут"
    end
  end

  test "missing, empty and wrong-type text fields keep fixed field names in diagnostics" do
    sync!()

    cases = [
      {"missing_basis", "missing_field", "basis"},
      {"empty_basis", "empty_field", "basis"},
      {"wrong_type_basis", "invalid_field_type", "basis"},
      {"missing_action", "missing_field", "action"},
      {"empty_action", "empty_field", "action"},
      {"wrong_type_action", "invalid_field_type", "action"},
      {"missing_changes", "missing_field", "changes"},
      {"empty_changes", "empty_field", "changes"},
      {"wrong_type_changes", "invalid_field_type", "changes"}
    ]

    for {mode, code, field} <- cases do
      Repo.delete_all(Analysis)
      FakeApi.reset()
      FakeApi.set_mode(%{"mode" => mode})

      log =
        ExUnit.CaptureLog.capture_log(fn ->
          assert {:ok, %{analysis: analysis}} = Analyst.bootstrap()
          assert analysis.status == "invalid"
        end)

      expected =
        "stage=structure code=#{code} finish_reason=stop prompt_tokens=1 completion_tokens=1 total_tokens=2 product_id=white_musk field=#{field}"

      analysis = Repo.one(Analysis)
      assert analysis.error == expected
      assert log =~ "analyst_failure #{expected}"
      refute log =~ "changes="
      refute analysis.error =~ "code=unknown"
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
    assert analysis.error == "stage=internal code=exception"
    assert log =~ "analyst_failure stage=internal code=exception"
    refute analysis.error =~ "code=unknown"
    refute log =~ "code=unknown"
    refute analysis.error =~ "SECRET_PAYLOAD_MARKER"
    refute log =~ "SECRET_PAYLOAD_MARKER"
  end
end
