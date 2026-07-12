# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.EndpointConfigurationTest do
  use ExUnit.Case, async: false
  alias AshTypescript.Rpc.Codegen

  setup do
    Application.put_env(:ash_typescript, :enable_namespace_files, false)
    :ok
  end

  describe "format_endpoint_for_typescript/1" do
    test "formats string endpoint as quoted literal" do
      assert Codegen.format_endpoint_for_typescript("/rpc/run") == "\"/rpc/run\""
    end

    test "formats custom string endpoint as quoted literal" do
      assert Codegen.format_endpoint_for_typescript("http://localhost:4000/api/rpc") ==
               "\"http://localhost:4000/api/rpc\""
    end

    test "formats runtime expression as-is" do
      assert Codegen.format_endpoint_for_typescript({:runtime_expr, "getRunEndpoint()"}) ==
               "getRunEndpoint()"
    end

    test "formats namespaced runtime expression as-is" do
      assert Codegen.format_endpoint_for_typescript(
               {:runtime_expr, "CustomTypes.getRunEndpoint()"}
             ) == "CustomTypes.getRunEndpoint()"
    end

    test "formats deeply namespaced runtime expression as-is" do
      assert Codegen.format_endpoint_for_typescript(
               {:runtime_expr, "Config.Endpoints.getRunEndpoint()"}
             ) == "Config.Endpoints.getRunEndpoint()"
    end
  end

  describe "integration with codegen" do
    test "generates correct TypeScript with string endpoints" do
      {:ok, generated} =
        AshTypescript.Test.CodegenTestHelper.generate_all_content(:ash_typescript,
          run_endpoint: "/rpc/run",
          validate_endpoint: "/rpc/validate"
        )

      # The global endpoint becomes the helper's default `endpoint` parameter;
      # the fetch call itself uses the parameter.
      assert generated =~
               ~r/function executeActionRpcRequest<T>\([\s\S]*?endpoint: string = "\/rpc\/run"/

      assert generated =~
               ~r/function executeValidationRpcRequest<T>\([\s\S]*?endpoint: string = "\/rpc\/validate"/

      assert generated =~ ~r/await fetchFunction\(endpoint, fetchOptions\)/
    end

    test "generates correct TypeScript with runtime expression endpoints" do
      {:ok, generated} =
        AshTypescript.Test.CodegenTestHelper.generate_all_content(:ash_typescript,
          run_endpoint: {:runtime_expr, "CustomTypes.getRunEndpoint()"},
          validate_endpoint: {:runtime_expr, "CustomTypes.getValidateEndpoint()"}
        )

      assert generated =~
               ~r/function executeActionRpcRequest<T>\([\s\S]*?endpoint: string = CustomTypes\.getRunEndpoint\(\)/

      assert generated =~
               ~r/function executeValidationRpcRequest<T>\([\s\S]*?endpoint: string = CustomTypes\.getValidateEndpoint\(\)/

      # Runtime expressions must be emitted unquoted.
      refute generated =~ ~r/endpoint: string = "CustomTypes/
    end

    test "generates correct TypeScript with mixed endpoint types" do
      {:ok, generated} =
        AshTypescript.Test.CodegenTestHelper.generate_all_content(:ash_typescript,
          run_endpoint: {:runtime_expr, "CustomTypes.getRunEndpoint()"},
          validate_endpoint: "/rpc/validate"
        )

      assert generated =~
               ~r/function executeActionRpcRequest<T>\([\s\S]*?endpoint: string = CustomTypes\.getRunEndpoint\(\)/

      assert generated =~
               ~r/function executeValidationRpcRequest<T>\([\s\S]*?endpoint: string = "\/rpc\/validate"/
    end
  end

  describe "per-domain endpoint overrides" do
    # AshTypescript.Test.SecondDomain declares domain-level overrides
    # (`run_endpoint "/api/second/run"`, `validate_endpoint "/api/second/validate"`),
    # so its actions must pass those endpoints to the request helpers, while
    # actions from domains without overrides keep the helper's default.

    test "action functions in an override domain pass the domain run endpoint" do
      {:ok, generated} = generate()

      body = function_body(generated, "listUsersSecond<")

      assert body =~
               ~r/executeActionRpcRequest<[\s\S]*?>\(\s*payload,\s*config,\s*"\/api\/second\/run"\s*\);/
    end

    test "validation functions in an override domain pass the domain validate endpoint" do
      {:ok, generated} = generate()

      body = function_body(generated, "validateListUsersSecond(")

      assert body =~
               ~r/executeValidationRpcRequest<[\s\S]*?>\(\s*payload,\s*config,\s*"\/api\/second\/validate"\s*\);/
    end

    test "action functions in domains without overrides keep the default-endpoint call" do
      {:ok, generated} = generate()

      body = function_body(generated, "getTodoById<")

      assert body =~ ~r/executeActionRpcRequest<[\s\S]*?>\(\s*payload,\s*config\s*\);/
      refute body =~ "/api/second"
    end

    test "validation functions in domains without overrides keep the default-endpoint call" do
      {:ok, generated} = generate()

      body = function_body(generated, "validateGetTodoById(")

      assert body =~ ~r/executeValidationRpcRequest<[\s\S]*?>\(\s*payload,\s*config\s*\);/
      refute body =~ "/api/second"
    end

    test "domain overrides do not change the helper defaults" do
      {:ok, generated} = generate()

      assert generated =~
               ~r/function executeActionRpcRequest<T>\([\s\S]*?endpoint: string = "\/rpc\/run"/

      assert generated =~
               ~r/function executeValidationRpcRequest<T>\([\s\S]*?endpoint: string = "\/rpc\/validate"/
    end
  end

  defp generate do
    AshTypescript.Test.CodegenTestHelper.generate_all_content(:ash_typescript,
      run_endpoint: "/rpc/run",
      validate_endpoint: "/rpc/validate"
    )
  end

  # Slices the generated content down to a single exported function so
  # assertions cannot accidentally match a later function's helper call.
  # `marker` includes the char after the name (`<` or `(`) to disambiguate
  # e.g. `listUsersSecond<` from `listUsersSecondChannel<`.
  defp function_body(generated, marker) do
    [_, rest] = String.split(generated, "export async function #{marker}", parts: 2)

    case String.split(rest, "\nexport ", parts: 2) do
      [body, _] -> body
      [body] -> body
    end
  end
end
