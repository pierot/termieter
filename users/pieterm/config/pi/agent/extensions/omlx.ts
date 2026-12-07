import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { existsSync, readFileSync } from "node:fs";
import { homedir } from "node:os";

// Registers the provider "omlx" with each chat model that oMLX serves.
// A Mac without a local oMLX server has the server URL in this file.
const URL_FILE = `${homedir()}/.omlx/base_url`;
const BASE_URL = existsSync(URL_FILE) ? readFileSync(URL_FILE, "utf8").trim() : "http://127.0.0.1:9000/v1";
// Inference-only oMLX sub key. OpenCode uses the same file.
const KEY_FILE = `${homedir()}/.omlx/opencode.key`;
const EFFORT_LEVELS = ["minimal", "low", "medium", "high", "xhigh", "max"];

type Listed = { id: string; model_type: string; max_model_len: number | null };
type Status = { id: string; max_tokens: number; thinking_default: boolean | null; reasoning_efforts: string[] };

async function get<T>(path: string, signal: AbortSignal): Promise<T> {
  const key = readFileSync(KEY_FILE, "utf8").trim();
  const response = await fetch(`${BASE_URL}${path}`, {
    headers: { Authorization: `Bearer ${key}` },
    signal: AbortSignal.any([signal, AbortSignal.timeout(2000)]),
  });
  return (await response.json()) as T;
}

async function fetchModels(signal: AbortSignal) {
  const [listed, status] = await Promise.all([
    get<{ data: Listed[] }>("/models", signal),
    get<{ models: Status[] }>("/models/status", signal),
  ]);
  return listed.data
    .filter((model) => model.model_type === "llm" || model.model_type === "vlm")
    .map((model) => {
      const details = status.models.find((entry) => entry.id === model.id);
      const efforts = details?.reasoning_efforts ?? [];
      return {
        id: model.id,
        name: model.id,
        // oMLX reports a thinking default only for a model with a thinking switch.
        reasoning: details?.thinking_default != null,
        input: (model.model_type === "vlm" ? ["text", "image"] : ["text"]) as ("text" | "image")[],
        cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 },
        contextWindow: model.max_model_len ?? 128000,
        maxTokens: details?.max_tokens ?? 32768,
        // oMLX takes enable_thinking and reasoning_effort as request fields.
        compat: { thinkingFormat: "qwen" as const, supportsReasoningEffort: efforts.length > 0 },
        // A level that the chat template of the model does not know is not available.
        thinkingLevelMap: efforts.length
          ? Object.fromEntries(EFFORT_LEVELS.map((level) => [level, efforts.includes(level) ? level : null]))
          : undefined,
      };
    });
}

export default async function (pi: ExtensionAPI) {
  pi.registerProvider("omlx", {
    name: "oMLX",
    baseUrl: BASE_URL,
    apiKey: `!cat ${KEY_FILE}`,
    api: "openai-completions",
    // The models at the start of pi. When oMLX does not answer, the list is empty.
    models: await fetchModels(new AbortController().signal).catch(() => []),
    // The models after a change in oMLX while pi runs.
    refreshModels: ({ signal }) => fetchModels(signal),
  });
}
