// Made by tools/make-prices.py from models.dev, LiteLLM and tools/prices/official.json. Do not edit.
// The price table the app ships with: used until a daily refresh brings a newer one.

enum BundledPrices {
    static let built = "2026-12-27T10:57:22Z"
    static let json = #"""
{
 "built": "2026-12-27",
 "format": 1,
 "liteLLM": {
  "chat-latest": {
   "cache_read_input_token_cost": 5e-07,
   "cache_read_input_token_cost_batches": 2.5e-07,
   "input_cost_per_token": 5e-06,
   "input_cost_per_token_batches": 2.5e-06,
   "litellm_provider": "openai",
   "output_cost_per_token": 3e-05,
   "output_cost_per_token_batches": 1.5e-05
  },
  "claude-mythos-5": {
   "cache_creation_input_token_cost": 1.25e-05,
   "cache_creation_input_token_cost_above_1hr": 2e-05,
   "cache_creation_input_token_cost_batches": 6.25e-06,
   "cache_read_input_token_cost": 1e-06,
   "cache_read_input_token_cost_batches": 5e-07,
   "input_cost_per_token": 1e-05,
   "input_cost_per_token_batches": 5e-06,
   "litellm_provider": "anthropic",
   "output_cost_per_token": 5e-05,
   "output_cost_per_token_batches": 2.5e-05
  },
  "claude-mythos-5-1": {
   "cache_creation_input_token_cost": 1.25e-05,
   "cache_creation_input_token_cost_above_1hr": 2e-05,
   "cache_creation_input_token_cost_batches": 6.25e-06,
   "cache_read_input_token_cost": 2.5e-07,
   "cache_read_input_token_cost_batches": 1.25e-07,
   "input_cost_per_token": 1e-05,
   "input_cost_per_token_batches": 5e-06,
   "litellm_provider": "anthropic",
   "output_cost_per_token": 5e-05,
   "output_cost_per_token_batches": 2.5e-05
  },
  "claude-mythos-5-2": {
   "cache_creation_input_token_cost": 1e-05,
   "cache_creation_input_token_cost_above_1hr": 1.6e-05,
   "cache_creation_input_token_cost_batches": 5e-06,
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_batches": 1e-07,
   "input_cost_per_token": 8e-06,
   "input_cost_per_token_batches": 4e-06,
   "litellm_provider": "anthropic",
   "output_cost_per_token": 4e-05,
   "output_cost_per_token_batches": 2e-05
  },
  "claude-mythos-preview": {
   "cache_creation_input_token_cost": 1.25e-05,
   "cache_creation_input_token_cost_above_1hr": 2e-05,
   "cache_creation_input_token_cost_batches": 6.25e-06,
   "cache_read_input_token_cost": 1e-06,
   "cache_read_input_token_cost_batches": 5e-07,
   "input_cost_per_token": 1e-05,
   "input_cost_per_token_batches": 5e-06,
   "litellm_provider": "anthropic",
   "output_cost_per_token": 5e-05,
   "output_cost_per_token_batches": 2.5e-05
  },
  "claude-sonnet-4-5": {
   "cache_creation_input_token_cost": 3.75e-06,
   "cache_creation_input_token_cost_above_1hr": 6e-06,
   "cache_creation_input_token_cost_batches": 1.875e-06,
   "cache_read_input_token_cost": 3e-07,
   "cache_read_input_token_cost_batches": 1.5e-07,
   "input_cost_per_token": 3e-06,
   "input_cost_per_token_batches": 1.5e-06,
   "litellm_provider": "anthropic",
   "output_cost_per_token": 1.5e-05,
   "output_cost_per_token_batches": 7.5e-06
  },
  "codestral-mamba-latest": {
   "cache_read_input_token_cost": 2.5e-08,
   "cache_read_input_token_cost_batches": 1.25e-08,
   "input_cost_per_token": 2.5e-07,
   "input_cost_per_token_batches": 1.25e-07,
   "litellm_provider": "mistral",
   "output_cost_per_token": 2.5e-07,
   "output_cost_per_token_batches": 1.25e-07
  },
  "computer-use-preview": {
   "cache_read_input_token_cost_batches": 0.0,
   "input_cost_per_token": 3e-06,
   "input_cost_per_token_batches": 1.5e-06,
   "litellm_provider": "openai",
   "output_cost_per_token": 1.2e-05,
   "output_cost_per_token_batches": 6e-06
  },
  "daybreak-blue-latest": {
   "cache_creation_input_token_cost": 6.25e-06,
   "cache_creation_input_token_cost_above_272k_tokens": 1.25e-05,
   "cache_read_input_token_cost": 5e-07,
   "cache_read_input_token_cost_above_272k_tokens": 1e-06,
   "input_cost_per_token": 5e-06,
   "input_cost_per_token_above_272k_tokens": 1e-05,
   "litellm_provider": "openai",
   "output_cost_per_token": 3e-05,
   "output_cost_per_token_above_272k_tokens": 4.5e-05
  },
  "daybreak-red-latest": {
   "cache_creation_input_token_cost": 1.5625e-05,
   "cache_creation_input_token_cost_above_272k_tokens": 3.125e-05,
   "cache_read_input_token_cost": 1.25e-06,
   "cache_read_input_token_cost_above_272k_tokens": 2.5e-06,
   "input_cost_per_token": 1.25e-05,
   "input_cost_per_token_above_272k_tokens": 2.5e-05,
   "litellm_provider": "openai",
   "output_cost_per_token": 7.5e-05,
   "output_cost_per_token_above_272k_tokens": 0.0001125
  },
  "deep-research-pro-preview-12-2025": {
   "input_cost_per_image": 0.0011,
   "input_cost_per_token": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "gemini",
   "output_cost_per_token": 1.2e-05,
   "output_cost_per_token_batches": 6e-06
  },
  "deepseek-chat": {
   "cache_read_input_token_cost": 2.8e-08,
   "input_cost_per_token": 2.8e-07,
   "litellm_provider": "deepseek",
   "output_cost_per_token": 4.2e-07
  },
  "deepseek-coder": {
   "cache_read_input_token_cost": 1.4e-08,
   "input_cost_per_token": 1.4e-07,
   "input_cost_per_token_cache_hit": 1.4e-08,
   "litellm_provider": "deepseek",
   "output_cost_per_token": 2.8e-07
  },
  "deepseek-r1": {
   "cache_read_input_token_cost": 1.4e-07,
   "input_cost_per_token": 5.5e-07,
   "input_cost_per_token_cache_hit": 1.4e-07,
   "litellm_provider": "deepseek",
   "output_cost_per_token": 2.19e-06
  },
  "deepseek-reasoner": {
   "cache_read_input_token_cost": 2.8e-08,
   "input_cost_per_token": 2.8e-07,
   "litellm_provider": "deepseek",
   "output_cost_per_token": 4.2e-07
  },
  "deepseek-v3": {
   "cache_creation_input_token_cost": 0.0,
   "cache_read_input_token_cost": 7e-08,
   "input_cost_per_token": 2.7e-07,
   "input_cost_per_token_cache_hit": 7e-08,
   "litellm_provider": "deepseek",
   "output_cost_per_token": 1.1e-06
  },
  "deepseek-v3.2": {
   "cache_read_input_token_cost": 2.8e-08,
   "input_cost_per_token": 2.8e-07,
   "input_cost_per_token_cache_hit": 2.8e-08,
   "litellm_provider": "deepseek",
   "output_cost_per_token": 4e-07
  },
  "deepseek-v4-pro-0813": {
   "cache_read_input_token_cost": 1.32e-07,
   "input_cost_per_token": 1.32e-06,
   "litellm_provider": "dashscope",
   "output_cost_per_token": 3.96e-06
  },
  "deepseek-v4.1-flash": {
   "cache_read_input_token_cost": 6e-09,
   "input_cost_per_token": 3e-07,
   "litellm_provider": "dashscope",
   "output_cost_per_token": 1.2e-06
  },
  "deepseek-v4.1-flash-1017": {
   "cache_read_input_token_cost": 6e-09,
   "input_cost_per_token": 3e-07,
   "litellm_provider": "dashscope",
   "output_cost_per_token": 1.2e-06
  },
  "devstral-latest": {
   "cache_read_input_token_cost": 4e-08,
   "cache_read_input_token_cost_batches": 2e-08,
   "input_cost_per_token": 4e-07,
   "input_cost_per_token_batches": 2e-07,
   "litellm_provider": "mistral",
   "output_cost_per_token": 2e-06,
   "output_cost_per_token_batches": 1e-06
  },
  "devstral-medium-latest": {
   "cache_read_input_token_cost": 4e-08,
   "cache_read_input_token_cost_batches": 2e-08,
   "input_cost_per_token": 4e-07,
   "input_cost_per_token_batches": 2e-07,
   "litellm_provider": "mistral",
   "output_cost_per_token": 2e-06,
   "output_cost_per_token_batches": 1e-06
  },
  "devstral-small-latest": {
   "cache_read_input_token_cost": 1e-08,
   "cache_read_input_token_cost_batches": 5e-09,
   "input_cost_per_token": 1e-07,
   "input_cost_per_token_batches": 5e-08,
   "litellm_provider": "mistral",
   "output_cost_per_token": 3e-07,
   "output_cost_per_token_batches": 1.5e-07
  },
  "ft:gpt-3.5-turbo": {
   "input_cost_per_token": 3e-06,
   "input_cost_per_token_batches": 1.5e-06,
   "litellm_provider": "openai",
   "output_cost_per_token": 6e-06,
   "output_cost_per_token_batches": 3e-06
  },
  "ft:gpt-3.5-turbo-0125": {
   "cache_read_input_token_cost_batches": 0.0,
   "input_cost_per_token": 3e-06,
   "input_cost_per_token_batches": 1.5e-06,
   "litellm_provider": "openai",
   "output_cost_per_token": 6e-06,
   "output_cost_per_token_batches": 3e-06
  },
  "ft:gpt-3.5-turbo-0613": {
   "cache_read_input_token_cost_batches": 0.0,
   "input_cost_per_token": 3e-06,
   "input_cost_per_token_batches": 1.5e-06,
   "litellm_provider": "openai",
   "output_cost_per_token": 6e-06,
   "output_cost_per_token_batches": 3e-06
  },
  "ft:gpt-3.5-turbo-1106": {
   "cache_read_input_token_cost_batches": 0.0,
   "input_cost_per_token": 3e-06,
   "input_cost_per_token_batches": 1.5e-06,
   "litellm_provider": "openai",
   "output_cost_per_token": 6e-06,
   "output_cost_per_token_batches": 3e-06
  },
  "ft:gpt-4-0613": {
   "cache_read_input_token_cost_batches": 0.0,
   "input_cost_per_token": 3e-05,
   "input_cost_per_token_batches": 1.5e-05,
   "litellm_provider": "openai",
   "output_cost_per_token": 6e-05,
   "output_cost_per_token_batches": 3e-05
  },
  "gemini-2.5-computer-use-preview-10-2025": {
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_above_200k_tokens": 2.5e-06,
   "litellm_provider": "gemini",
   "output_cost_per_token": 1e-05,
   "output_cost_per_token_above_200k_tokens": 1.5e-05
  },
  "gemini-3.1-flash-lite-preview": {
   "cache_read_input_audio_token_cost": 5e-08,
   "cache_read_input_token_cost": 2.5e-08,
   "cache_read_input_token_cost_batches": 1.25e-08,
   "cache_read_input_token_cost_flex": 1.25e-08,
   "cache_read_input_token_cost_priority": 4.5e-08,
   "google_maps_grounding_cost_per_query": 0.014,
   "input_cost_per_audio_token": 5e-07,
   "input_cost_per_audio_token_batches": 2.5e-07,
   "input_cost_per_token": 2.5e-07,
   "input_cost_per_token_batches": 1.25e-07,
   "input_cost_per_token_flex": 1.25e-07,
   "input_cost_per_token_priority": 4.5e-07,
   "litellm_provider": "gemini",
   "output_cost_per_reasoning_token": 1.5e-06,
   "output_cost_per_token": 1.5e-06,
   "output_cost_per_token_batches": 7.5e-07,
   "output_cost_per_token_flex": 7.5e-07,
   "output_cost_per_token_priority": 2.7e-06
  },
  "gemini-exp-1114": {
   "input_cost_per_token": 0,
   "input_cost_per_token_above_128k_tokens": 0,
   "litellm_provider": "gemini",
   "output_cost_per_token": 0,
   "output_cost_per_token_above_128k_tokens": 0
  },
  "gemini-exp-1206": {
   "cache_read_input_token_cost": 3e-08,
   "cache_read_input_token_cost_batches": 1.5e-08,
   "input_cost_per_audio_token": 1e-06,
   "input_cost_per_audio_token_batches": 1.5e-07,
   "input_cost_per_token": 3e-07,
   "input_cost_per_token_batches": 1.5e-07,
   "litellm_provider": "gemini",
   "output_cost_per_reasoning_token": 2.5e-06,
   "output_cost_per_token": 2.5e-06,
   "output_cost_per_token_batches": 1.25e-06
  },
  "gemini-gemma-2-27b-it": {
   "cache_read_input_token_cost_batches": 0.0,
   "input_cost_per_token": 3.5e-07,
   "input_cost_per_token_batches": 1.75e-07,
   "litellm_provider": "gemini",
   "output_cost_per_token": 1.05e-06,
   "output_cost_per_token_batches": 5.25e-07
  },
  "gemini-gemma-2-9b-it": {
   "cache_read_input_token_cost_batches": 0.0,
   "input_cost_per_token": 3.5e-07,
   "input_cost_per_token_batches": 1.75e-07,
   "litellm_provider": "gemini",
   "output_cost_per_token": 1.05e-06,
   "output_cost_per_token_batches": 5.25e-07
  },
  "gemini-omni-1.1-flash": {
   "cache_read_input_token_cost_batches": 0.0,
   "input_cost_per_audio_token": 1.5e-06,
   "input_cost_per_audio_token_batches": 7.5e-07,
   "input_cost_per_token": 1.5e-06,
   "input_cost_per_token_batches": 7.5e-07,
   "litellm_provider": "gemini",
   "output_cost_per_reasoning_token": 9e-06,
   "output_cost_per_token": 9e-06,
   "output_cost_per_token_batches": 4.5e-06,
   "output_cost_per_video_token": 1.2e-05
  },
  "gemini-omni-1.2-flash": {
   "cache_read_input_token_cost_batches": 0.0,
   "input_cost_per_image_token": 1.5e-06,
   "input_cost_per_token": 1.5e-06,
   "input_cost_per_token_batches": 7.5e-07,
   "input_cost_per_video_token": 1.5e-06,
   "litellm_provider": "gemini",
   "output_cost_per_reasoning_token": 9e-06,
   "output_cost_per_token": 9e-06,
   "output_cost_per_token_batches": 4.5e-06,
   "output_cost_per_video_token": 1.2e-05
  },
  "gemini-omni-flash-preview": {
   "cache_read_input_token_cost_batches": 0.0,
   "input_cost_per_audio_token": 1.5e-06,
   "input_cost_per_audio_token_batches": 7.5e-07,
   "input_cost_per_token": 1.5e-06,
   "input_cost_per_token_batches": 7.5e-07,
   "litellm_provider": "gemini",
   "output_cost_per_reasoning_token": 9e-06,
   "output_cost_per_token": 9e-06,
   "output_cost_per_token_batches": 4.5e-06,
   "output_cost_per_video_token": 1.2e-05
  },
  "gemini-robotics-er-2-preview": {
   "cache_read_input_token_cost": 1e-07,
   "cache_read_input_token_cost_batches": 5e-08,
   "input_cost_per_audio_token": 1e-06,
   "input_cost_per_token": 1e-06,
   "input_cost_per_token_batches": 5e-07,
   "litellm_provider": "gemini",
   "output_cost_per_reasoning_token": 5e-06,
   "output_cost_per_token": 5e-06,
   "output_cost_per_token_batches": 2.5e-06
  },
  "gemini-robotics-er-2-streaming-preview": {
   "input_cost_per_audio_token": 1e-06,
   "input_cost_per_token": 1e-06,
   "litellm_provider": "gemini",
   "output_cost_per_token": 5e-06
  },
  "gemma-3-27b-it": {
   "input_cost_per_audio_per_second": 0,
   "input_cost_per_audio_per_second_above_128k_tokens": 0,
   "input_cost_per_character": 0,
   "input_cost_per_character_above_128k_tokens": 0,
   "input_cost_per_image": 0,
   "input_cost_per_image_above_128k_tokens": 0,
   "input_cost_per_token": 0,
   "input_cost_per_token_above_128k_tokens": 0,
   "input_cost_per_video_per_second": 0,
   "input_cost_per_video_per_second_above_128k_tokens": 0,
   "litellm_provider": "gemini",
   "output_cost_per_character": 0,
   "output_cost_per_character_above_128k_tokens": 0,
   "output_cost_per_token": 0,
   "output_cost_per_token_above_128k_tokens": 0
  },
  "genie-4": {
   "cache_read_input_token_cost_batches": 0.0,
   "input_cost_per_image_token": 1.5e-06,
   "input_cost_per_token": 1.5e-06,
   "input_cost_per_token_batches": 7.5e-07,
   "litellm_provider": "gemini",
   "output_cost_per_token": 9e-06,
   "output_cost_per_token_batches": 4.5e-06,
   "output_cost_per_video_token": 1.75e-05
  },
  "glm-4.5-airx": {
   "input_cost_per_token": 1.1e-06,
   "litellm_provider": "zai",
   "output_cost_per_token": 4.5e-06
  },
  "glm-4.5-x": {
   "input_cost_per_token": 2.2e-06,
   "litellm_provider": "zai",
   "output_cost_per_token": 8.9e-06
  },
  "glm-5-2": {
   "cache_read_input_token_cost": 1.4e-07,
   "cache_read_input_token_cost_batches": 7e-08,
   "input_cost_per_token": 1.4e-06,
   "input_cost_per_token_batches": 7e-07,
   "litellm_provider": "mistral",
   "output_cost_per_token": 4.4e-06,
   "output_cost_per_token_batches": 2.2e-06
  },
  "glm-5-code": {
   "cache_creation_input_token_cost": 0,
   "cache_read_input_token_cost": 3e-07,
   "input_cost_per_token": 1.2e-06,
   "litellm_provider": "zai",
   "output_cost_per_token": 5e-06
  },
  "glm-5-latest": {
   "cache_read_input_token_cost": 1.4e-07,
   "cache_read_input_token_cost_batches": 7e-08,
   "input_cost_per_token": 1.4e-06,
   "input_cost_per_token_batches": 7e-07,
   "litellm_provider": "mistral",
   "output_cost_per_token": 4.4e-06,
   "output_cost_per_token_batches": 2.2e-06
  },
  "gpt-3.5-turbo": {
   "cache_read_input_token_cost_batches": 0.0,
   "input_cost_per_token": 5e-07,
   "input_cost_per_token_batches": 2.5e-07,
   "litellm_provider": "openai",
   "output_cost_per_token": 1.5e-06,
   "output_cost_per_token_batches": 7.5e-07
  },
  "gpt-3.5-turbo-0125": {
   "input_cost_per_token": 5e-07,
   "input_cost_per_token_batches": 2.5e-07,
   "litellm_provider": "openai",
   "output_cost_per_token": 1.5e-06,
   "output_cost_per_token_batches": 7.5e-07
  },
  "gpt-3.5-turbo-1106": {
   "input_cost_per_token": 1e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "openai",
   "output_cost_per_token": 2e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "gpt-3.5-turbo-16k": {
   "cache_read_input_token_cost_batches": 0.0,
   "input_cost_per_token": 3e-06,
   "input_cost_per_token_batches": 1.5e-06,
   "litellm_provider": "openai",
   "output_cost_per_token": 4e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "gpt-4": {
   "cache_read_input_token_cost_batches": 0.0,
   "input_cost_per_token": 3e-05,
   "input_cost_per_token_batches": 1.5e-05,
   "litellm_provider": "openai",
   "output_cost_per_token": 6e-05,
   "output_cost_per_token_batches": 3e-05
  },
  "gpt-4-0613": {
   "input_cost_per_token": 3e-05,
   "input_cost_per_token_batches": 1.5e-05,
   "litellm_provider": "openai",
   "output_cost_per_token": 6e-05,
   "output_cost_per_token_batches": 3e-05
  },
  "gpt-4-1106-preview": {
   "cache_read_input_token_cost_batches": 0.0,
   "input_cost_per_token": 1e-05,
   "input_cost_per_token_batches": 5e-06,
   "litellm_provider": "openai",
   "output_cost_per_token": 3e-05,
   "output_cost_per_token_batches": 1.5e-05
  },
  "gpt-4-turbo": {
   "cache_read_input_token_cost_batches": 0.0,
   "input_cost_per_token": 1e-05,
   "input_cost_per_token_batches": 5e-06,
   "litellm_provider": "openai",
   "output_cost_per_token": 3e-05,
   "output_cost_per_token_batches": 1.5e-05
  },
  "gpt-4.1-nano": {
   "cache_read_input_token_cost": 2.5e-08,
   "cache_read_input_token_cost_priority": 5e-08,
   "input_cost_per_token": 1e-07,
   "input_cost_per_token_batches": 5e-08,
   "input_cost_per_token_priority": 2e-07,
   "litellm_provider": "openai",
   "output_cost_per_token": 4e-07,
   "output_cost_per_token_batches": 2e-07,
   "output_cost_per_token_priority": 8e-07
  },
  "gpt-4o-mini-search-preview": {
   "cache_read_input_token_cost": 7.5e-08,
   "input_cost_per_token": 1.5e-07,
   "input_cost_per_token_batches": 7.5e-08,
   "litellm_provider": "openai",
   "output_cost_per_token": 6e-07,
   "output_cost_per_token_batches": 3e-07
  },
  "gpt-4o-search-preview": {
   "cache_read_input_token_cost": 1.25e-06,
   "input_cost_per_token": 2.5e-06,
   "input_cost_per_token_batches": 1.25e-06,
   "litellm_provider": "openai",
   "output_cost_per_token": 1e-05,
   "output_cost_per_token_batches": 5e-06
  },
  "gpt-5": {
   "cache_read_input_token_cost": 1.25e-07,
   "cache_read_input_token_cost_batches": 6.25e-08,
   "cache_read_input_token_cost_flex": 6.25e-08,
   "cache_read_input_token_cost_priority": 2.5e-07,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_batches": 6.25e-07,
   "input_cost_per_token_flex": 6.25e-07,
   "input_cost_per_token_priority": 2.5e-06,
   "litellm_provider": "openai",
   "output_cost_per_token": 1e-05,
   "output_cost_per_token_batches": 5e-06,
   "output_cost_per_token_flex": 5e-06,
   "output_cost_per_token_priority": 2e-05
  },
  "gpt-5-chat": {
   "cache_read_input_token_cost": 1.25e-07,
   "cache_read_input_token_cost_batches": 6.25e-08,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_batches": 6.25e-07,
   "litellm_provider": "openai",
   "output_cost_per_token": 1e-05,
   "output_cost_per_token_batches": 5e-06
  },
  "gpt-5-chat-latest": {
   "cache_read_input_token_cost": 1.25e-07,
   "cache_read_input_token_cost_batches": 6.25e-08,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_batches": 6.25e-07,
   "litellm_provider": "openai",
   "output_cost_per_token": 1e-05,
   "output_cost_per_token_batches": 5e-06
  },
  "gpt-5-codex": {
   "cache_read_input_token_cost": 1.25e-07,
   "cache_read_input_token_cost_batches": 6.25e-08,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_batches": 6.25e-07,
   "litellm_provider": "openai",
   "output_cost_per_token": 1e-05,
   "output_cost_per_token_batches": 5e-06
  },
  "gpt-5-mini": {
   "cache_read_input_token_cost": 2.5e-08,
   "cache_read_input_token_cost_batches": 1.25e-08,
   "cache_read_input_token_cost_flex": 1.25e-08,
   "cache_read_input_token_cost_priority": 4.5e-08,
   "input_cost_per_token": 2.5e-07,
   "input_cost_per_token_batches": 1.25e-07,
   "input_cost_per_token_flex": 1.25e-07,
   "input_cost_per_token_priority": 4.5e-07,
   "litellm_provider": "openai",
   "output_cost_per_token": 2e-06,
   "output_cost_per_token_batches": 1e-06,
   "output_cost_per_token_flex": 1e-06,
   "output_cost_per_token_priority": 3.6e-06
  },
  "gpt-5-nano": {
   "cache_read_input_token_cost": 5e-09,
   "cache_read_input_token_cost_batches": 2.5e-09,
   "cache_read_input_token_cost_flex": 2.5e-09,
   "input_cost_per_token": 5e-08,
   "input_cost_per_token_batches": 2.5e-08,
   "input_cost_per_token_flex": 2.5e-08,
   "litellm_provider": "openai",
   "output_cost_per_token": 4e-07,
   "output_cost_per_token_batches": 2e-07,
   "output_cost_per_token_flex": 2e-07
  },
  "gpt-5-pro": {
   "input_cost_per_token": 1.5e-05,
   "input_cost_per_token_batches": 7.5e-06,
   "litellm_provider": "openai",
   "output_cost_per_token": 0.00012,
   "output_cost_per_token_batches": 6e-05
  },
  "gpt-5-search-api": {
   "cache_read_input_token_cost": 1.25e-07,
   "cache_read_input_token_cost_batches": 6.25e-08,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_batches": 6.25e-07,
   "litellm_provider": "openai",
   "output_cost_per_token": 1e-05,
   "output_cost_per_token_batches": 5e-06
  },
  "gpt-5.1-chat-latest": {
   "cache_read_input_token_cost": 1.25e-07,
   "cache_read_input_token_cost_batches": 6.25e-08,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_batches": 6.25e-07,
   "litellm_provider": "openai",
   "output_cost_per_token": 1e-05,
   "output_cost_per_token_batches": 5e-06
  },
  "gpt-5.1-codex": {
   "cache_read_input_token_cost": 1.25e-07,
   "cache_read_input_token_cost_batches": 6.25e-08,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_batches": 6.25e-07,
   "litellm_provider": "openai",
   "output_cost_per_token": 1e-05,
   "output_cost_per_token_batches": 5e-06
  },
  "gpt-5.1-codex-max": {
   "cache_read_input_token_cost": 1.25e-07,
   "cache_read_input_token_cost_batches": 6.25e-08,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_batches": 6.25e-07,
   "litellm_provider": "openai",
   "output_cost_per_token": 1e-05,
   "output_cost_per_token_batches": 5e-06
  },
  "gpt-5.1-codex-mini": {
   "cache_read_input_token_cost": 2.5e-08,
   "cache_read_input_token_cost_batches": 1.25e-08,
   "input_cost_per_token": 2.5e-07,
   "input_cost_per_token_batches": 1.25e-07,
   "litellm_provider": "openai",
   "output_cost_per_token": 2e-06,
   "output_cost_per_token_batches": 1e-06
  },
  "gpt-5.2-chat-latest": {
   "cache_read_input_token_cost": 1.75e-07,
   "cache_read_input_token_cost_batches": 8.75e-08,
   "input_cost_per_token": 1.75e-06,
   "input_cost_per_token_batches": 8.75e-07,
   "litellm_provider": "openai",
   "output_cost_per_token": 1.4e-05,
   "output_cost_per_token_batches": 7e-06
  },
  "gpt-5.2-codex": {
   "cache_read_input_token_cost": 1.75e-07,
   "cache_read_input_token_cost_batches": 8.75e-08,
   "input_cost_per_token": 1.75e-06,
   "input_cost_per_token_batches": 8.75e-07,
   "litellm_provider": "openai",
   "output_cost_per_token": 1.4e-05,
   "output_cost_per_token_batches": 7e-06
  },
  "gpt-5.3-chat-latest": {
   "cache_read_input_token_cost": 1.75e-07,
   "cache_read_input_token_cost_batches": 8.75e-08,
   "input_cost_per_token": 1.75e-06,
   "input_cost_per_token_batches": 8.75e-07,
   "litellm_provider": "openai",
   "output_cost_per_token": 1.4e-05,
   "output_cost_per_token_batches": 7e-06
  },
  "gpt-5.5-cyber": {
   "cache_read_input_token_cost": 1.25e-06,
   "cache_read_input_token_cost_batches": 6.25e-07,
   "input_cost_per_token": 1.25e-05,
   "input_cost_per_token_batches": 6.25e-06,
   "litellm_provider": "openai",
   "output_cost_per_token": 7.5e-05,
   "output_cost_per_token_batches": 3.75e-05
  },
  "gpt-5.5-cyber-preview": {
   "cache_read_input_token_cost": 1.25e-06,
   "cache_read_input_token_cost_batches": 6.25e-07,
   "input_cost_per_token": 1.25e-05,
   "input_cost_per_token_batches": 6.25e-06,
   "litellm_provider": "openai",
   "output_cost_per_token": 7.5e-05,
   "output_cost_per_token_batches": 3.75e-05
  },
  "gpt-5.6-cyber": {
   "cache_creation_input_token_cost": 1.5625e-05,
   "cache_creation_input_token_cost_above_12hr": 3.125e-05,
   "cache_creation_input_token_cost_above_272k_tokens": 3.125e-05,
   "cache_read_input_token_cost": 1.25e-06,
   "cache_read_input_token_cost_above_272k_tokens": 2.5e-06,
   "input_cost_per_token": 1.25e-05,
   "input_cost_per_token_above_272k_tokens": 2.5e-05,
   "litellm_provider": "openai",
   "output_cost_per_token": 7.5e-05,
   "output_cost_per_token_above_272k_tokens": 0.0001125
  },
  "gpt-6-astra-law": {
   "cache_read_input_token_cost": 1e-06,
   "cache_read_input_token_cost_above_272k_tokens": 2e-06,
   "input_cost_per_token": 1e-05,
   "input_cost_per_token_above_272k_tokens": 2e-05,
   "litellm_provider": "openai",
   "output_cost_per_token": 5e-05,
   "output_cost_per_token_above_272k_tokens": 7.5e-05
  },
  "gpt-6-cyber": {
   "cache_creation_input_token_cost": 2.5e-05,
   "cache_creation_input_token_cost_above_12hr": 5e-05,
   "cache_creation_input_token_cost_above_12hr_above_272k_tokens": 0.0001,
   "cache_creation_input_token_cost_above_272k_tokens": 5e-05,
   "cache_read_input_token_cost": 2e-06,
   "cache_read_input_token_cost_above_272k_tokens": 4e-06,
   "input_cost_per_token": 2e-05,
   "input_cost_per_token_above_272k_tokens": 4e-05,
   "litellm_provider": "openai",
   "output_cost_per_token": 0.0001,
   "output_cost_per_token_above_272k_tokens": 0.00015
  },
  "gpt-6-rosalind": {
   "cache_creation_input_token_cost": 1.25e-05,
   "cache_creation_input_token_cost_above_12hr": 2.5e-05,
   "cache_creation_input_token_cost_above_12hr_above_272k_tokens": 5e-05,
   "cache_creation_input_token_cost_above_272k_tokens": 2.5e-05,
   "cache_read_input_token_cost": 1e-06,
   "cache_read_input_token_cost_above_272k_tokens": 2e-06,
   "input_cost_per_token": 1e-05,
   "input_cost_per_token_above_272k_tokens": 2e-05,
   "litellm_provider": "openai",
   "output_cost_per_token": 5e-05,
   "output_cost_per_token_above_272k_tokens": 7.5e-05
  },
  "gpt-6.2-astra-law": {
   "cache_creation_input_token_cost": 1e-05,
   "cache_creation_input_token_cost_above_12hr": 2e-05,
   "cache_creation_input_token_cost_above_12hr_above_272k_tokens": 4e-05,
   "cache_creation_input_token_cost_above_272k_tokens": 2e-05,
   "cache_read_input_token_cost": 4e-07,
   "cache_read_input_token_cost_above_272k_tokens": 8e-07,
   "input_cost_per_token": 8e-06,
   "input_cost_per_token_above_272k_tokens": 1.6e-05,
   "litellm_provider": "openai",
   "output_cost_per_token": 4e-05,
   "output_cost_per_token_above_272k_tokens": 6e-05
  },
  "gpt-6.2-cyber": {
   "cache_creation_input_token_cost": 5e-05,
   "cache_creation_input_token_cost_above_12hr": 0.0001,
   "cache_creation_input_token_cost_above_12hr_above_272k_tokens": 0.0002,
   "cache_creation_input_token_cost_above_272k_tokens": 0.0001,
   "cache_read_input_token_cost": 2e-06,
   "cache_read_input_token_cost_above_272k_tokens": 4e-06,
   "input_cost_per_token": 4e-05,
   "input_cost_per_token_above_272k_tokens": 8e-05,
   "litellm_provider": "openai",
   "output_cost_per_token": 0.0002,
   "output_cost_per_token_above_272k_tokens": 0.0003
  },
  "gpt-6.3-astra-law": {
   "cache_creation_input_token_cost": 1e-05,
   "cache_creation_input_token_cost_above_12hr": 2e-05,
   "cache_creation_input_token_cost_above_12hr_above_272k_tokens": 4e-05,
   "cache_creation_input_token_cost_above_272k_tokens": 2e-05,
   "cache_read_input_token_cost": 4e-07,
   "cache_read_input_token_cost_above_272k_tokens": 8e-07,
   "input_cost_per_token": 8e-06,
   "input_cost_per_token_above_272k_tokens": 1.6e-05,
   "litellm_provider": "openai",
   "output_cost_per_token": 4e-05,
   "output_cost_per_token_above_272k_tokens": 6e-05
  },
  "gpt-audio": {
   "cache_read_input_token_cost_batches": 0.0,
   "input_cost_per_audio_token": 3.2e-05,
   "input_cost_per_audio_token_batches": 1.25e-06,
   "input_cost_per_token": 2.5e-06,
   "input_cost_per_token_batches": 1.25e-06,
   "litellm_provider": "openai",
   "output_cost_per_audio_token": 6.4e-05,
   "output_cost_per_token": 1e-05,
   "output_cost_per_token_batches": 5e-06
  },
  "gpt-audio-1.5": {
   "cache_read_input_token_cost_batches": 0.0,
   "input_cost_per_audio_token": 3.2e-05,
   "input_cost_per_audio_token_batches": 1.25e-06,
   "input_cost_per_token": 2.5e-06,
   "input_cost_per_token_batches": 1.25e-06,
   "litellm_provider": "openai",
   "output_cost_per_audio_token": 6.4e-05,
   "output_cost_per_token": 1e-05,
   "output_cost_per_token_batches": 5e-06
  },
  "gpt-audio-mini": {
   "cache_read_input_token_cost_batches": 0.0,
   "input_cost_per_audio_token": 1e-05,
   "input_cost_per_audio_token_batches": 3e-07,
   "input_cost_per_token": 6e-07,
   "input_cost_per_token_batches": 3e-07,
   "litellm_provider": "openai",
   "output_cost_per_audio_token": 2e-05,
   "output_cost_per_token": 2.4e-06,
   "output_cost_per_token_batches": 1.2e-06
  },
  "gpt-rosalind-discovery": {
   "cache_read_input_token_cost": 5e-07,
   "cache_read_input_token_cost_batches": 2.5e-07,
   "input_cost_per_token": 5e-06,
   "input_cost_per_token_batches": 2.5e-06,
   "litellm_provider": "openai",
   "output_cost_per_token": 2.5e-05,
   "output_cost_per_token_batches": 1.25e-05
  },
  "gpt-rosalind-research": {
   "cache_read_input_token_cost": 5e-07,
   "cache_read_input_token_cost_batches": 2.5e-07,
   "input_cost_per_token": 5e-06,
   "input_cost_per_token_batches": 2.5e-06,
   "litellm_provider": "openai",
   "output_cost_per_token": 2.5e-05,
   "output_cost_per_token_batches": 1.25e-05
  },
  "grok-4.20": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 3.2e-07,
   "cache_read_input_token_cost_batches": 1.6e-07,
   "input_cost_per_image_token": 1.25e-06,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_above_200k_tokens": 2.5e-06,
   "input_cost_per_token_above_200k_tokens_batches": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2.5e-06,
   "output_cost_per_token_above_200k_tokens": 5e-06,
   "output_cost_per_token_above_200k_tokens_batches": 4e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "grok-4.20-0309": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 3.2e-07,
   "cache_read_input_token_cost_batches": 1.6e-07,
   "input_cost_per_image_token": 1.25e-06,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_above_200k_tokens": 2.5e-06,
   "input_cost_per_token_above_200k_tokens_batches": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2.5e-06,
   "output_cost_per_token_above_200k_tokens": 5e-06,
   "output_cost_per_token_above_200k_tokens_batches": 4e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "grok-4.20-beta": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 3.2e-07,
   "cache_read_input_token_cost_batches": 1.6e-07,
   "input_cost_per_image_token": 1.25e-06,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_above_200k_tokens": 2.5e-06,
   "input_cost_per_token_above_200k_tokens_batches": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2.5e-06,
   "output_cost_per_token_above_200k_tokens": 5e-06,
   "output_cost_per_token_above_200k_tokens_batches": 4e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "grok-4.20-beta-0309": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 3.2e-07,
   "cache_read_input_token_cost_batches": 1.6e-07,
   "input_cost_per_image_token": 1.25e-06,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_above_200k_tokens": 2.5e-06,
   "input_cost_per_token_above_200k_tokens_batches": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2.5e-06,
   "output_cost_per_token_above_200k_tokens": 5e-06,
   "output_cost_per_token_above_200k_tokens_batches": 4e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "grok-4.20-beta-0309-non-reasoning": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 3.2e-07,
   "cache_read_input_token_cost_batches": 1.6e-07,
   "input_cost_per_image_token": 1.25e-06,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_above_200k_tokens": 2.5e-06,
   "input_cost_per_token_above_200k_tokens_batches": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2.5e-06,
   "output_cost_per_token_above_200k_tokens": 5e-06,
   "output_cost_per_token_above_200k_tokens_batches": 4e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "grok-4.20-beta-0309-reasoning": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 3.2e-07,
   "cache_read_input_token_cost_batches": 1.6e-07,
   "input_cost_per_image_token": 1.25e-06,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_above_200k_tokens": 2.5e-06,
   "input_cost_per_token_above_200k_tokens_batches": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2.5e-06,
   "output_cost_per_token_above_200k_tokens": 5e-06,
   "output_cost_per_token_above_200k_tokens_batches": 4e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "grok-4.20-beta-latest": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 3.2e-07,
   "cache_read_input_token_cost_batches": 1.6e-07,
   "input_cost_per_image_token": 1.25e-06,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_above_200k_tokens": 2.5e-06,
   "input_cost_per_token_above_200k_tokens_batches": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2.5e-06,
   "output_cost_per_token_above_200k_tokens": 5e-06,
   "output_cost_per_token_above_200k_tokens_batches": 4e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "grok-4.20-beta-latest-non-reasoning": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 3.2e-07,
   "cache_read_input_token_cost_batches": 1.6e-07,
   "input_cost_per_image_token": 1.25e-06,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_above_200k_tokens": 2.5e-06,
   "input_cost_per_token_above_200k_tokens_batches": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2.5e-06,
   "output_cost_per_token_above_200k_tokens": 5e-06,
   "output_cost_per_token_above_200k_tokens_batches": 4e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "grok-4.20-beta-latest-reasoning": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 3.2e-07,
   "cache_read_input_token_cost_batches": 1.6e-07,
   "input_cost_per_image_token": 1.25e-06,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_above_200k_tokens": 2.5e-06,
   "input_cost_per_token_above_200k_tokens_batches": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2.5e-06,
   "output_cost_per_token_above_200k_tokens": 5e-06,
   "output_cost_per_token_above_200k_tokens_batches": 4e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "grok-4.20-beta-non-reasoning": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 3.2e-07,
   "cache_read_input_token_cost_batches": 1.6e-07,
   "input_cost_per_image_token": 1.25e-06,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_above_200k_tokens": 2.5e-06,
   "input_cost_per_token_above_200k_tokens_batches": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2.5e-06,
   "output_cost_per_token_above_200k_tokens": 5e-06,
   "output_cost_per_token_above_200k_tokens_batches": 4e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "grok-4.20-beta-reasoning": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 3.2e-07,
   "cache_read_input_token_cost_batches": 1.6e-07,
   "input_cost_per_image_token": 1.25e-06,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_above_200k_tokens": 2.5e-06,
   "input_cost_per_token_above_200k_tokens_batches": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2.5e-06,
   "output_cost_per_token_above_200k_tokens": 5e-06,
   "output_cost_per_token_above_200k_tokens_batches": 4e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "grok-4.20-experimental-beta-0304": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 3.2e-07,
   "cache_read_input_token_cost_batches": 1.6e-07,
   "input_cost_per_image_token": 1.25e-06,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_above_200k_tokens": 2.5e-06,
   "input_cost_per_token_above_200k_tokens_batches": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2.5e-06,
   "output_cost_per_token_above_200k_tokens": 5e-06,
   "output_cost_per_token_above_200k_tokens_batches": 4e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "grok-4.20-experimental-beta-0304-non-reasoning": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 3.2e-07,
   "cache_read_input_token_cost_batches": 1.6e-07,
   "input_cost_per_image_token": 1.25e-06,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_above_200k_tokens": 2.5e-06,
   "input_cost_per_token_above_200k_tokens_batches": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2.5e-06,
   "output_cost_per_token_above_200k_tokens": 5e-06,
   "output_cost_per_token_above_200k_tokens_batches": 4e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "grok-4.20-experimental-beta-0304-reasoning": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 3.2e-07,
   "cache_read_input_token_cost_batches": 1.6e-07,
   "input_cost_per_image_token": 1.25e-06,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_above_200k_tokens": 2.5e-06,
   "input_cost_per_token_above_200k_tokens_batches": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2.5e-06,
   "output_cost_per_token_above_200k_tokens": 5e-06,
   "output_cost_per_token_above_200k_tokens_batches": 4e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "grok-4.20-experimental-beta-latest": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 3.2e-07,
   "cache_read_input_token_cost_batches": 1.6e-07,
   "input_cost_per_image_token": 1.25e-06,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_above_200k_tokens": 2.5e-06,
   "input_cost_per_token_above_200k_tokens_batches": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2.5e-06,
   "output_cost_per_token_above_200k_tokens": 5e-06,
   "output_cost_per_token_above_200k_tokens_batches": 4e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "grok-4.20-experimental-beta-non-reasoning-latest": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 3.2e-07,
   "cache_read_input_token_cost_batches": 1.6e-07,
   "input_cost_per_image_token": 1.25e-06,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_above_200k_tokens": 2.5e-06,
   "input_cost_per_token_above_200k_tokens_batches": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2.5e-06,
   "output_cost_per_token_above_200k_tokens": 5e-06,
   "output_cost_per_token_above_200k_tokens_batches": 4e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "grok-4.20-experimental-beta-reasoning-latest": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 3.2e-07,
   "cache_read_input_token_cost_batches": 1.6e-07,
   "input_cost_per_image_token": 1.25e-06,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_above_200k_tokens": 2.5e-06,
   "input_cost_per_token_above_200k_tokens_batches": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2.5e-06,
   "output_cost_per_token_above_200k_tokens": 5e-06,
   "output_cost_per_token_above_200k_tokens_batches": 4e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "grok-4.20-multi-agent": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 3.2e-07,
   "cache_read_input_token_cost_batches": 1.6e-07,
   "input_cost_per_image_token": 1.25e-06,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_above_200k_tokens": 2.5e-06,
   "input_cost_per_token_above_200k_tokens_batches": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2.5e-06,
   "output_cost_per_token_above_200k_tokens": 5e-06,
   "output_cost_per_token_above_200k_tokens_batches": 4e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "grok-4.20-multi-agent-beta-0309": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 3.2e-07,
   "cache_read_input_token_cost_batches": 1.6e-07,
   "input_cost_per_image_token": 1.25e-06,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_above_200k_tokens": 2.5e-06,
   "input_cost_per_token_above_200k_tokens_batches": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2.5e-06,
   "output_cost_per_token_above_200k_tokens": 5e-06,
   "output_cost_per_token_above_200k_tokens_batches": 4e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "grok-4.20-multi-agent-beta-latest": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 3.2e-07,
   "cache_read_input_token_cost_batches": 1.6e-07,
   "input_cost_per_image_token": 1.25e-06,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_above_200k_tokens": 2.5e-06,
   "input_cost_per_token_above_200k_tokens_batches": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2.5e-06,
   "output_cost_per_token_above_200k_tokens": 5e-06,
   "output_cost_per_token_above_200k_tokens_batches": 4e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "grok-4.20-multi-agent-experimental-beta-0304": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 3.2e-07,
   "cache_read_input_token_cost_batches": 1.6e-07,
   "input_cost_per_image_token": 1.25e-06,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_above_200k_tokens": 2.5e-06,
   "input_cost_per_token_above_200k_tokens_batches": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2.5e-06,
   "output_cost_per_token_above_200k_tokens": 5e-06,
   "output_cost_per_token_above_200k_tokens_batches": 4e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "grok-4.20-multi-agent-experimental-beta-latest": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 3.2e-07,
   "cache_read_input_token_cost_batches": 1.6e-07,
   "input_cost_per_image_token": 1.25e-06,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_above_200k_tokens": 2.5e-06,
   "input_cost_per_token_above_200k_tokens_batches": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2.5e-06,
   "output_cost_per_token_above_200k_tokens": 5e-06,
   "output_cost_per_token_above_200k_tokens_batches": 4e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "grok-4.20-multi-agent-latest": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 3.2e-07,
   "cache_read_input_token_cost_batches": 1.6e-07,
   "input_cost_per_image_token": 1.25e-06,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_above_200k_tokens": 2.5e-06,
   "input_cost_per_token_above_200k_tokens_batches": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2.5e-06,
   "output_cost_per_token_above_200k_tokens": 5e-06,
   "output_cost_per_token_above_200k_tokens_batches": 4e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "grok-4.20-non-reasoning": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 3.2e-07,
   "cache_read_input_token_cost_batches": 1.6e-07,
   "input_cost_per_image_token": 1.25e-06,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_above_200k_tokens": 2.5e-06,
   "input_cost_per_token_above_200k_tokens_batches": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2.5e-06,
   "output_cost_per_token_above_200k_tokens": 5e-06,
   "output_cost_per_token_above_200k_tokens_batches": 4e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "grok-4.20-non-reasoning-gv2": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 3.2e-07,
   "cache_read_input_token_cost_batches": 1.6e-07,
   "input_cost_per_image_token": 1.25e-06,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_above_200k_tokens": 2.5e-06,
   "input_cost_per_token_above_200k_tokens_batches": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2.5e-06,
   "output_cost_per_token_above_200k_tokens": 5e-06,
   "output_cost_per_token_above_200k_tokens_batches": 4e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "grok-4.20-non-reasoning-latest": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 3.2e-07,
   "cache_read_input_token_cost_batches": 1.6e-07,
   "input_cost_per_image_token": 1.25e-06,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_above_200k_tokens": 2.5e-06,
   "input_cost_per_token_above_200k_tokens_batches": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2.5e-06,
   "output_cost_per_token_above_200k_tokens": 5e-06,
   "output_cost_per_token_above_200k_tokens_batches": 4e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "grok-4.20-reasoning": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 3.2e-07,
   "cache_read_input_token_cost_batches": 1.6e-07,
   "input_cost_per_image_token": 1.25e-06,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_above_200k_tokens": 2.5e-06,
   "input_cost_per_token_above_200k_tokens_batches": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2.5e-06,
   "output_cost_per_token_above_200k_tokens": 5e-06,
   "output_cost_per_token_above_200k_tokens_batches": 4e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "grok-4.20-reasoning-gv2": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 3.2e-07,
   "cache_read_input_token_cost_batches": 1.6e-07,
   "input_cost_per_image_token": 1.25e-06,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_above_200k_tokens": 2.5e-06,
   "input_cost_per_token_above_200k_tokens_batches": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2.5e-06,
   "output_cost_per_token_above_200k_tokens": 5e-06,
   "output_cost_per_token_above_200k_tokens_batches": 4e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "grok-4.20-reasoning-latest": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 3.2e-07,
   "cache_read_input_token_cost_batches": 1.6e-07,
   "input_cost_per_image_token": 1.25e-06,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_above_200k_tokens": 2.5e-06,
   "input_cost_per_token_above_200k_tokens_batches": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2.5e-06,
   "output_cost_per_token_above_200k_tokens": 5e-06,
   "output_cost_per_token_above_200k_tokens_batches": 4e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "grok-4.3-latest": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 3.2e-07,
   "cache_read_input_token_cost_batches": 1.6e-07,
   "input_cost_per_image_token": 1.25e-06,
   "input_cost_per_token": 1.25e-06,
   "input_cost_per_token_above_200k_tokens": 2.5e-06,
   "input_cost_per_token_above_200k_tokens_batches": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2.5e-06,
   "output_cost_per_token_above_200k_tokens": 5e-06,
   "output_cost_per_token_above_200k_tokens_batches": 4e-06,
   "output_cost_per_token_batches": 2e-06
  },
  "grok-4.5-latest": {
   "cache_read_input_token_cost": 3e-07,
   "cache_read_input_token_cost_above_200k_tokens": 6e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 4.8e-07,
   "cache_read_input_token_cost_batches": 2.4e-07,
   "input_cost_per_image_token": 2e-06,
   "input_cost_per_token": 2e-06,
   "input_cost_per_token_above_200k_tokens": 4e-06,
   "input_cost_per_token_above_200k_tokens_batches": 3.2e-06,
   "input_cost_per_token_batches": 1.6e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 6e-06,
   "output_cost_per_token_above_200k_tokens": 1.2e-05,
   "output_cost_per_token_above_200k_tokens_batches": 9.6e-06,
   "output_cost_per_token_batches": 4.8e-06
  },
  "grok-4.6-latest": {
   "cache_read_input_token_cost": 5e-07,
   "cache_read_input_token_cost_above_200k_tokens": 1e-06,
   "cache_read_input_token_cost_above_200k_tokens_batches": 8e-07,
   "cache_read_input_token_cost_batches": 4e-07,
   "input_cost_per_image_token": 2e-06,
   "input_cost_per_token": 2e-06,
   "input_cost_per_token_above_200k_tokens": 4e-06,
   "input_cost_per_token_above_200k_tokens_batches": 3.2e-06,
   "input_cost_per_token_batches": 1.6e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 6e-06,
   "output_cost_per_token_above_200k_tokens": 1.2e-05,
   "output_cost_per_token_above_200k_tokens_batches": 9.6e-06,
   "output_cost_per_token_batches": 4.8e-06
  },
  "grok-4.7-latest": {
   "cache_read_input_token_cost": 5e-07,
   "cache_read_input_token_cost_above_200k_tokens": 1e-06,
   "cache_read_input_token_cost_above_200k_tokens_batches": 8e-07,
   "cache_read_input_token_cost_batches": 4e-07,
   "input_cost_per_image_token": 2e-06,
   "input_cost_per_token": 2e-06,
   "input_cost_per_token_above_200k_tokens": 4e-06,
   "input_cost_per_token_above_200k_tokens_batches": 3.2e-06,
   "input_cost_per_token_batches": 1.6e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 6e-06,
   "output_cost_per_token_above_200k_tokens": 1.2e-05,
   "output_cost_per_token_above_200k_tokens_batches": 9.6e-06,
   "output_cost_per_token_batches": 4.8e-06
  },
  "grok-build-0.1": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "input_cost_per_image_token": 1e-06,
   "input_cost_per_token": 1e-06,
   "input_cost_per_token_above_200k_tokens": 2e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2e-06,
   "output_cost_per_token_above_200k_tokens": 4e-06
  },
  "grok-build-latest": {
   "cache_read_input_token_cost": 3e-07,
   "cache_read_input_token_cost_above_200k_tokens": 6e-07,
   "cache_read_input_token_cost_above_200k_tokens_batches": 4.8e-07,
   "cache_read_input_token_cost_batches": 2.4e-07,
   "input_cost_per_image_token": 2e-06,
   "input_cost_per_token": 2e-06,
   "input_cost_per_token_above_200k_tokens": 4e-06,
   "input_cost_per_token_above_200k_tokens_batches": 3.2e-06,
   "input_cost_per_token_batches": 1.6e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 6e-06,
   "output_cost_per_token_above_200k_tokens": 1.2e-05,
   "output_cost_per_token_above_200k_tokens_batches": 9.6e-06,
   "output_cost_per_token_batches": 4.8e-06
  },
  "grok-code-fast": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "input_cost_per_image_token": 1e-06,
   "input_cost_per_token": 1e-06,
   "input_cost_per_token_above_200k_tokens": 2e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2e-06,
   "output_cost_per_token_above_200k_tokens": 4e-06
  },
  "grok-code-fast-1": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "input_cost_per_image_token": 1e-06,
   "input_cost_per_token": 1e-06,
   "input_cost_per_token_above_200k_tokens": 2e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2e-06,
   "output_cost_per_token_above_200k_tokens": 4e-06
  },
  "grok-code-fast-1-0825": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_above_200k_tokens": 4e-07,
   "input_cost_per_image_token": 1e-06,
   "input_cost_per_token": 1e-06,
   "input_cost_per_token_above_200k_tokens": 2e-06,
   "litellm_provider": "xai",
   "output_cost_per_token": 2e-06,
   "output_cost_per_token_above_200k_tokens": 4e-06
  },
  "kimi-k2.5": {
   "cache_read_input_token_cost": 1e-07,
   "input_cost_per_token": 6e-07,
   "litellm_provider": "moonshot",
   "output_cost_per_token": 3e-06
  },
  "labs-leanstral-1-5": {
   "input_cost_per_token": 0.0,
   "litellm_provider": "mistral",
   "output_cost_per_token": 0.0
  },
  "labs-leanstral-1-5-1": {
   "input_cost_per_token": 0.0,
   "litellm_provider": "mistral",
   "output_cost_per_token": 0.0
  },
  "learnlm-1.5-pro-experimental": {
   "input_cost_per_audio_per_second": 0,
   "input_cost_per_audio_per_second_above_128k_tokens": 0,
   "input_cost_per_character": 0,
   "input_cost_per_character_above_128k_tokens": 0,
   "input_cost_per_image": 0,
   "input_cost_per_image_above_128k_tokens": 0,
   "input_cost_per_token": 0,
   "input_cost_per_token_above_128k_tokens": 0,
   "input_cost_per_video_per_second": 0,
   "input_cost_per_video_per_second_above_128k_tokens": 0,
   "litellm_provider": "gemini",
   "output_cost_per_character": 0,
   "output_cost_per_character_above_128k_tokens": 0,
   "output_cost_per_token": 0,
   "output_cost_per_token_above_128k_tokens": 0
  },
  "lyria-3-clip-preview": {
   "input_cost_per_token": 0,
   "litellm_provider": "gemini",
   "output_cost_per_image": 0.04,
   "output_cost_per_token": 0
  },
  "lyria-3-pro-preview": {
   "input_cost_per_token": 0,
   "litellm_provider": "gemini",
   "output_cost_per_image": 0.08,
   "output_cost_per_token": 0
  },
  "lyria-3.5": {
   "input_cost_per_token": 0,
   "litellm_provider": "gemini",
   "output_cost_per_image": 0.08,
   "output_cost_per_token": 0
  },
  "lyria-3.5-clip-preview": {
   "input_cost_per_token": 0,
   "litellm_provider": "gemini",
   "output_cost_per_image": 0.04,
   "output_cost_per_token": 0
  },
  "lyria-3.5-pro-preview": {
   "input_cost_per_token": 0,
   "litellm_provider": "gemini",
   "output_cost_per_image": 0.08,
   "output_cost_per_token": 0
  },
  "lyria-4": {
   "input_cost_per_token": 0.0,
   "litellm_provider": "gemini",
   "output_cost_per_image": 0.1,
   "output_cost_per_token": 0.0
  },
  "lyria-realtime-exp": {
   "input_cost_per_token": 0,
   "litellm_provider": "gemini",
   "output_cost_per_image": 0.08,
   "output_cost_per_token": 0
  },
  "magistral-small-latest": {
   "cache_read_input_token_cost": 1.5e-08,
   "cache_read_input_token_cost_batches": 7.5e-09,
   "input_cost_per_token": 1.5e-07,
   "input_cost_per_token_batches": 7.5e-08,
   "litellm_provider": "mistral",
   "output_cost_per_token": 6e-07,
   "output_cost_per_token_batches": 3e-07
  },
  "ministral-3-14b-2512": {
   "cache_read_input_token_cost": 2e-08,
   "cache_read_input_token_cost_batches": 1e-08,
   "input_cost_per_token": 2e-07,
   "input_cost_per_token_batches": 1e-07,
   "litellm_provider": "mistral",
   "output_cost_per_token": 2e-07,
   "output_cost_per_token_batches": 1e-07
  },
  "ministral-3-3b-2512": {
   "cache_read_input_token_cost": 1e-08,
   "cache_read_input_token_cost_batches": 5e-09,
   "input_cost_per_token": 1e-07,
   "input_cost_per_token_batches": 5e-08,
   "litellm_provider": "mistral",
   "output_cost_per_token": 1e-07,
   "output_cost_per_token_batches": 5e-08
  },
  "ministral-3-8b-2512": {
   "cache_read_input_token_cost": 1.5e-08,
   "cache_read_input_token_cost_batches": 7.5e-09,
   "input_cost_per_token": 1.5e-07,
   "input_cost_per_token_batches": 7.5e-08,
   "litellm_provider": "mistral",
   "output_cost_per_token": 1.5e-07,
   "output_cost_per_token_batches": 7.5e-08
  },
  "mistral-5-0-flash": {
   "cache_read_input_token_cost": 2.5e-08,
   "cache_read_input_token_cost_batches": 1.25e-08,
   "input_cost_per_token": 2.1e-07,
   "input_cost_per_token_batches": 1.05e-07,
   "litellm_provider": "mistral",
   "output_cost_per_token": 6e-07,
   "output_cost_per_token_batches": 3e-07
  },
  "mistral-5-0-nano": {
   "cache_read_input_token_cost": 1.25e-08,
   "cache_read_input_token_cost_batches": 6.25e-09,
   "input_cost_per_token": 1.05e-07,
   "input_cost_per_token_batches": 5.25e-08,
   "litellm_provider": "mistral",
   "output_cost_per_token": 3e-07,
   "output_cost_per_token_batches": 1.5e-07
  },
  "mistral-code-agent-latest": {
   "cache_read_input_token_cost": 4e-08,
   "cache_read_input_token_cost_batches": 2e-08,
   "input_cost_per_token": 4e-07,
   "input_cost_per_token_batches": 2e-07,
   "litellm_provider": "mistral",
   "output_cost_per_token": 2e-06,
   "output_cost_per_token_batches": 1e-06
  },
  "mistral-code-fim-latest": {
   "cache_read_input_token_cost": 3e-08,
   "cache_read_input_token_cost_batches": 1.5e-08,
   "input_cost_per_token": 3e-07,
   "input_cost_per_token_batches": 1.5e-07,
   "litellm_provider": "mistral",
   "output_cost_per_token": 9e-07,
   "output_cost_per_token_batches": 4.5e-07
  },
  "mistral-code-latest": {
   "cache_read_input_token_cost": 3e-08,
   "cache_read_input_token_cost_batches": 1.5e-08,
   "input_cost_per_token": 3e-07,
   "input_cost_per_token_batches": 1.5e-07,
   "litellm_provider": "mistral",
   "output_cost_per_token": 9e-07,
   "output_cost_per_token_batches": 4.5e-07
  },
  "mistral-large-3": {
   "cache_read_input_token_cost": 5e-08,
   "cache_read_input_token_cost_batches": 2.5e-08,
   "input_cost_per_token": 5e-07,
   "input_cost_per_token_batches": 2.5e-07,
   "litellm_provider": "mistral",
   "output_cost_per_token": 1.5e-06,
   "output_cost_per_token_batches": 7.5e-07
  },
  "mistral-large-4-0": {
   "cache_read_input_token_cost": 7e-08,
   "cache_read_input_token_cost_batches": 3.5e-08,
   "input_cost_per_token": 7e-07,
   "input_cost_per_token_batches": 3.5e-07,
   "litellm_provider": "mistral",
   "output_cost_per_token": 2.1e-06,
   "output_cost_per_token_batches": 1.05e-06
  },
  "mistral-medium": {
   "cache_read_input_token_cost": 1.5e-07,
   "cache_read_input_token_cost_batches": 7.5e-08,
   "input_cost_per_token": 1.5e-06,
   "input_cost_per_token_batches": 7.5e-07,
   "litellm_provider": "mistral",
   "output_cost_per_token": 7.5e-06,
   "output_cost_per_token_batches": 3.75e-06
  },
  "mistral-medium-3": {
   "cache_read_input_token_cost": 1.5e-07,
   "cache_read_input_token_cost_batches": 7.5e-08,
   "input_cost_per_token": 1.5e-06,
   "input_cost_per_token_batches": 7.5e-07,
   "litellm_provider": "mistral",
   "output_cost_per_token": 7.5e-06,
   "output_cost_per_token_batches": 3.75e-06
  },
  "mistral-medium-3-5": {
   "cache_read_input_token_cost": 1.5e-07,
   "cache_read_input_token_cost_batches": 7.5e-08,
   "input_cost_per_token": 1.5e-06,
   "input_cost_per_token_batches": 7.5e-07,
   "litellm_provider": "mistral",
   "output_cost_per_token": 7.5e-06,
   "output_cost_per_token_batches": 3.75e-06
  },
  "mistral-medium-3.5": {
   "cache_read_input_token_cost": 1.5e-07,
   "cache_read_input_token_cost_batches": 7.5e-08,
   "input_cost_per_token": 1.5e-06,
   "input_cost_per_token_batches": 7.5e-07,
   "litellm_provider": "mistral",
   "output_cost_per_token": 7.5e-06,
   "output_cost_per_token_batches": 3.75e-06
  },
  "mistral-small": {
   "cache_read_input_token_cost": 1e-08,
   "cache_read_input_token_cost_batches": 5e-09,
   "input_cost_per_token": 1e-07,
   "input_cost_per_token_batches": 5e-08,
   "litellm_provider": "mistral",
   "output_cost_per_token": 3e-07,
   "output_cost_per_token_batches": 1.5e-07
  },
  "mistral-tiny": {
   "cache_read_input_token_cost": 2.5e-08,
   "cache_read_input_token_cost_batches": 1.25e-08,
   "input_cost_per_token": 2.5e-07,
   "input_cost_per_token_batches": 1.25e-07,
   "litellm_provider": "mistral",
   "output_cost_per_token": 2.5e-07,
   "output_cost_per_token_batches": 1.25e-07
  },
  "mistral-vibe-cli-fast": {
   "cache_read_input_token_cost": 1.5e-08,
   "cache_read_input_token_cost_batches": 7.5e-09,
   "input_cost_per_token": 1.5e-07,
   "input_cost_per_token_batches": 7.5e-08,
   "litellm_provider": "mistral",
   "output_cost_per_token": 6e-07,
   "output_cost_per_token_batches": 3e-07
  },
  "mistral-vibe-cli-latest": {
   "cache_read_input_token_cost": 1.5e-07,
   "cache_read_input_token_cost_batches": 7.5e-08,
   "input_cost_per_token": 1.5e-06,
   "input_cost_per_token_batches": 7.5e-07,
   "litellm_provider": "mistral",
   "output_cost_per_token": 7.5e-06,
   "output_cost_per_token_batches": 3.75e-06
  },
  "mistral-vibe-cli-with-tools": {
   "cache_read_input_token_cost": 1.5e-07,
   "cache_read_input_token_cost_batches": 7.5e-08,
   "input_cost_per_token": 1.5e-06,
   "input_cost_per_token_batches": 7.5e-07,
   "litellm_provider": "mistral",
   "output_cost_per_token": 7.5e-06,
   "output_cost_per_token_batches": 3.75e-06
  },
  "moonshot-v1-128k": {
   "input_cost_per_token": 2e-06,
   "litellm_provider": "moonshot",
   "output_cost_per_token": 5e-06
  },
  "moonshot-v1-128k-vision-preview": {
   "input_cost_per_token": 2e-06,
   "litellm_provider": "moonshot",
   "output_cost_per_token": 5e-06
  },
  "moonshot-v1-32k": {
   "input_cost_per_token": 1e-06,
   "litellm_provider": "moonshot",
   "output_cost_per_token": 3e-06
  },
  "moonshot-v1-32k-vision-preview": {
   "input_cost_per_token": 1e-06,
   "litellm_provider": "moonshot",
   "output_cost_per_token": 3e-06
  },
  "moonshot-v1-8k": {
   "input_cost_per_token": 2e-07,
   "litellm_provider": "moonshot",
   "output_cost_per_token": 2e-06
  },
  "moonshot-v1-8k-vision-preview": {
   "input_cost_per_token": 2e-07,
   "litellm_provider": "moonshot",
   "output_cost_per_token": 2e-06
  },
  "moonshot-v1-auto": {
   "input_cost_per_token": 2e-06,
   "litellm_provider": "moonshot",
   "output_cost_per_token": 5e-06
  },
  "o1": {
   "cache_read_input_token_cost": 7.5e-06,
   "input_cost_per_token": 1.5e-05,
   "input_cost_per_token_batches": 7.5e-06,
   "litellm_provider": "openai",
   "output_cost_per_token": 6e-05,
   "output_cost_per_token_batches": 3e-05
  },
  "o1-pro": {
   "input_cost_per_token": 0.00015,
   "input_cost_per_token_batches": 7.5e-05,
   "litellm_provider": "openai",
   "output_cost_per_token": 0.0006,
   "output_cost_per_token_batches": 0.0003
  },
  "o3": {
   "cache_read_input_token_cost": 5e-07,
   "cache_read_input_token_cost_flex": 2.5e-07,
   "cache_read_input_token_cost_priority": 8.75e-07,
   "input_cost_per_token": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "input_cost_per_token_flex": 1e-06,
   "input_cost_per_token_priority": 3.5e-06,
   "litellm_provider": "openai",
   "output_cost_per_token": 8e-06,
   "output_cost_per_token_batches": 4e-06,
   "output_cost_per_token_flex": 4e-06,
   "output_cost_per_token_priority": 1.4e-05
  },
  "o3-deep-research": {
   "cache_read_input_token_cost": 2.5e-06,
   "cache_read_input_token_cost_batches": 1.25e-06,
   "input_cost_per_token": 1e-05,
   "input_cost_per_token_batches": 5e-06,
   "litellm_provider": "openai",
   "output_cost_per_token": 4e-05,
   "output_cost_per_token_batches": 2e-05
  },
  "o3-mini": {
   "cache_read_input_token_cost": 5.5e-07,
   "input_cost_per_token": 1.1e-06,
   "input_cost_per_token_batches": 5.5e-07,
   "litellm_provider": "openai",
   "output_cost_per_token": 4.4e-06,
   "output_cost_per_token_batches": 2.2e-06
  },
  "o3-pro": {
   "input_cost_per_token": 2e-05,
   "input_cost_per_token_batches": 1e-05,
   "litellm_provider": "openai",
   "output_cost_per_token": 8e-05,
   "output_cost_per_token_batches": 4e-05
  },
  "o4-mini": {
   "cache_read_input_token_cost": 2.75e-07,
   "cache_read_input_token_cost_flex": 1.38e-07,
   "cache_read_input_token_cost_priority": 5e-07,
   "input_cost_per_token": 1.1e-06,
   "input_cost_per_token_batches": 5.5e-07,
   "input_cost_per_token_flex": 5.5e-07,
   "input_cost_per_token_priority": 2e-06,
   "litellm_provider": "openai",
   "output_cost_per_token": 4.4e-06,
   "output_cost_per_token_batches": 2.2e-06,
   "output_cost_per_token_flex": 2.2e-06,
   "output_cost_per_token_priority": 8e-06
  },
  "o4-mini-deep-research": {
   "cache_read_input_token_cost": 5e-07,
   "cache_read_input_token_cost_batches": 2.5e-07,
   "input_cost_per_token": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "openai",
   "output_cost_per_token": 8e-06,
   "output_cost_per_token_batches": 4e-06
  },
  "open-mistral-nemo": {
   "cache_read_input_token_cost": 3e-08,
   "cache_read_input_token_cost_batches": 1.5e-08,
   "input_cost_per_token": 3e-07,
   "input_cost_per_token_batches": 1.5e-07,
   "litellm_provider": "mistral",
   "output_cost_per_token": 3e-07,
   "output_cost_per_token_batches": 1.5e-07
  },
  "pixtral-large-latest": {
   "cache_read_input_token_cost": 2e-07,
   "cache_read_input_token_cost_batches": 1e-07,
   "input_cost_per_token": 2e-06,
   "input_cost_per_token_batches": 1e-06,
   "litellm_provider": "mistral",
   "output_cost_per_token": 6e-06,
   "output_cost_per_token_batches": 3e-06
  },
  "qwen-coder": {
   "input_cost_per_token": 3e-07,
   "litellm_provider": "dashscope",
   "output_cost_per_token": 1.5e-06
  },
  "qwen-turbo": {
   "input_cost_per_token": 5e-08,
   "litellm_provider": "dashscope",
   "output_cost_per_reasoning_token": 5e-07,
   "output_cost_per_token": 2e-07
  },
  "qwen-turbo-latest": {
   "input_cost_per_token": 5e-08,
   "litellm_provider": "dashscope",
   "output_cost_per_reasoning_token": 5e-07,
   "output_cost_per_token": 2e-07
  },
  "qwen3-next-80b-a3b-instruct": {
   "input_cost_per_token": 1.5e-07,
   "litellm_provider": "dashscope",
   "output_cost_per_token": 1.2e-06
  },
  "qwen3-next-80b-a3b-thinking": {
   "input_cost_per_token": 1.5e-07,
   "litellm_provider": "dashscope",
   "output_cost_per_token": 1.2e-06
  },
  "qwen3-vl-235b-a22b-instruct": {
   "input_cost_per_token": 4e-07,
   "litellm_provider": "dashscope",
   "output_cost_per_token": 1.6e-06
  },
  "qwen3-vl-235b-a22b-thinking": {
   "input_cost_per_token": 4e-07,
   "litellm_provider": "dashscope",
   "output_cost_per_token": 4e-06
  },
  "qwen3-vl-32b-instruct": {
   "input_cost_per_token": 1.6e-07,
   "litellm_provider": "dashscope",
   "output_cost_per_token": 6.4e-07
  },
  "qwen3-vl-32b-thinking": {
   "input_cost_per_token": 1.6e-07,
   "litellm_provider": "dashscope",
   "output_cost_per_token": 2.87e-06
  },
  "qwq-plus": {
   "input_cost_per_token": 8e-07,
   "litellm_provider": "dashscope",
   "output_cost_per_token": 2.4e-06
  },
  "zai-glm-5": {
   "cache_read_input_token_cost": 1.4e-07,
   "cache_read_input_token_cost_batches": 7e-08,
   "input_cost_per_token": 1.4e-06,
   "input_cost_per_token_batches": 7e-07,
   "litellm_provider": "mistral",
   "output_cost_per_token": 4.4e-06,
   "output_cost_per_token_batches": 2.2e-06
  },
  "zai-glm-5-2": {
   "cache_read_input_token_cost": 1.4e-07,
   "cache_read_input_token_cost_batches": 7e-08,
   "input_cost_per_token": 1.4e-06,
   "input_cost_per_token_batches": 7e-07,
   "litellm_provider": "mistral",
   "output_cost_per_token": 4.4e-06,
   "output_cost_per_token_batches": 2.2e-06
  },
  "zai-glm-latest": {
   "cache_read_input_token_cost": 1.4e-07,
   "cache_read_input_token_cost_batches": 7e-08,
   "input_cost_per_token": 1.4e-06,
   "input_cost_per_token_batches": 7e-07,
   "litellm_provider": "mistral",
   "output_cost_per_token": 4.4e-06,
   "output_cost_per_token_batches": 2.2e-06
  }
 },
 "modelsDev": {
  "alibaba": {
   "models": {
    "ZHIPU/GLM-5.2": {
     "cost": {
      "cache_read": 0.26,
      "input": 1.4,
      "output": 4.4
     },
     "release_date": "2026-06-16"
    },
    "ZHIPU/GLM-5.3": {
     "cost": {
      "cache_read": 0.26,
      "input": 1.4,
      "output": 4.4
     },
     "release_date": "2026-08-14"
    },
    "deepseek-v4-flash-0731": {
     "cost": {
      "cache_read": 0.044,
      "input": 0.44,
      "output": 1.32
     },
     "release_date": "2026-07-31"
    },
    "deepseek-v4.1-flash-1214": {
     "cost": {
      "cache_read": 0.006,
      "input": 0.3,
      "output": 1.2
     },
     "release_date": "2026-12-14"
    },
    "glm-5.2": {
     "cost": {
      "cache_read": 0.28,
      "cache_write": 0,
      "input": 1.4,
      "output": 4.4
     },
     "release_date": "2026-06-16"
    },
    "glm-5.2-fast-preview": {
     "cost": {
      "cache_read": 0.56,
      "input": 2.8,
      "output": 8.8
     },
     "release_date": "2026-06-16"
    },
    "glm-5.3-prime": {
     "cost": {
      "cache_read": 0.56,
      "input": 2.8,
      "output": 8.8
     },
     "release_date": "2026-08-14"
    },
    "glm-5.4": {
     "cost": {
      "cache_read": 0.28,
      "input": 1.4,
      "output": 4.4
     },
     "release_date": "2026-11-23"
    },
    "kimi-k3": {
     "cost": {
      "cache_read": 0.3,
      "cache_write": 3,
      "input": 3,
      "output": 15
     },
     "release_date": "2026-07-16"
    },
    "kimi-k3.1-pro": {
     "cost": {
      "cache_read": 0.184,
      "cache_write": 1.837,
      "input": 1.837,
      "output": 9.611
     },
     "release_date": "2026-10-23"
    },
    "kimi-k3.1-pro-prime": {
     "cost": {
      "cache_read": 0.2,
      "input": 4,
      "output": 20
     },
     "release_date": "2026-10-23"
    },
    "kimi/kimi-k3": {
     "cost": {
      "cache_read": 0.3,
      "input": 3,
      "output": 15
     },
     "release_date": "2026-07-16"
    },
    "mindlab/macaron-v1-tall": {
     "cost": {
      "cache_read": 0.08,
      "cache_write": 0.08,
      "input": 0.45,
      "output": 2.6
     },
     "release_date": "2026-07-21"
    },
    "mindlab/macaron-v1.1-coding-venti": {
     "cost": {
      "cache_read": 0.22,
      "cache_write": 0.22,
      "input": 1.19,
      "output": 3.74
     },
     "release_date": "2026-09-22"
    },
    "mindlab/macaron-v1.1-venti": {
     "cost": {
      "cache_read": 0.22,
      "cache_write": 0.22,
      "input": 1.19,
      "output": 3.74
     },
     "release_date": "2026-09-22"
    },
    "mindlab/macaron-v1.1-venti-max": {
     "cost": {
      "cache_read": 0.2,
      "cache_write": 4,
      "input": 4,
      "output": 20
     },
     "release_date": "2026-09-22"
    },
    "mindlab/macaron-v1.1-venti-pro": {
     "cost": {
      "cache_read": 0.1,
      "cache_write": 0.1,
      "input": 2,
      "output": 10
     },
     "release_date": "2026-09-22"
    },
    "mindlab/macaron-v1.1-venti-ultra": {
     "cost": {
      "cache_read": 0.2,
      "cache_write": 4,
      "input": 4,
      "output": 20
     },
     "release_date": "2026-09-22"
    },
    "qwen-flash": {
     "cost": {
      "cache_read": 0.01,
      "cache_write": 0.0625,
      "context_over_200k": {
       "cache_read": 0.05,
       "cache_write": 0.3125,
       "input": 0.25,
       "output": 2
      },
      "input": 0.05,
      "output": 0.4,
      "tiers": [
       {
        "cache_read": 0.05,
        "cache_write": 0.3125,
        "input": 0.25,
        "output": 2,
        "tier": {
         "size": 256000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2025-07-28"
    },
    "qwen-flash-character": {
     "cost": {
      "cache_read": 0.01,
      "input": 0.05,
      "output": 0.4
     },
     "release_date": "2026-01-13"
    },
    "qwen-max": {
     "cost": {
      "cache_read": 0.32,
      "input": 1.6,
      "output": 6.4
     },
     "release_date": "2024-04-03"
    },
    "qwen-mt-flash": {
     "cost": {
      "input": 0.16,
      "output": 0.49
     },
     "release_date": "2025-11-11"
    },
    "qwen-mt-lite": {
     "cost": {
      "input": 0.12,
      "output": 0.36
     },
     "release_date": "2025-11-19"
    },
    "qwen-mt-plus": {
     "cost": {
      "input": 2.46,
      "output": 7.37
     },
     "release_date": "2025-01"
    },
    "qwen-plus": {
     "cost": {
      "cache_read": 0.08,
      "cache_write": 0.5,
      "context_over_200k": {
       "cache_read": 0.24,
       "cache_write": 1.5,
       "input": 1.2,
       "output": 3.6,
       "reasoning": 12
      },
      "input": 0.4,
      "output": 1.2,
      "reasoning": 4,
      "tiers": [
       {
        "cache_read": 0.24,
        "cache_write": 1.5,
        "input": 1.2,
        "output": 3.6,
        "reasoning": 12,
        "tier": {
         "size": 256000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2024-01-25"
    },
    "qwen-plus-character": {
     "cost": {
      "cache_read": 0.1,
      "input": 0.5,
      "output": 1.4
     },
     "release_date": "2026-01-30"
    },
    "qwen-plus-character-ja": {
     "cost": {
      "cache_read": 0.1,
      "input": 0.5,
      "output": 1.4
     },
     "release_date": "2024-01"
    },
    "qwen-vl-ocr": {
     "cost": {
      "input": 0.07,
      "output": 0.16
     },
     "release_date": "2024-10-28"
    },
    "qwen3-coder-flash": {
     "cost": {
      "cache_read": 0.06,
      "cache_write": 0.375,
      "input": 0.3,
      "output": 1.5,
      "tiers": [
       {
        "cache_read": 0.1,
        "cache_write": 0.625,
        "input": 0.5,
        "output": 2.5,
        "tier": {
         "size": 32000,
         "type": "context"
        }
       },
       {
        "cache_read": 0.16,
        "cache_write": 1,
        "input": 0.8,
        "output": 4,
        "tier": {
         "size": 128000,
         "type": "context"
        }
       },
       {
        "cache_read": 0.32,
        "cache_write": 2,
        "input": 1.6,
        "output": 9.6,
        "tier": {
         "size": 256000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2025-07-28"
    },
    "qwen3-omni-flash": {
     "cost": {
      "input": 0.43,
      "input_audio": 3.81,
      "output": 1.66,
      "output_audio": 15.11
     },
     "release_date": "2025-09-15"
    },
    "qwen3-vl-30b-a3b": {
     "cost": {
      "input": 0.2,
      "output": 0.8,
      "reasoning": 2.4
     },
     "release_date": "2025-04"
    },
    "qwen3-vl-plus": {
     "cost": {
      "cache_read": 0.04,
      "cache_write": 0.25,
      "input": 0.2,
      "output": 1.6,
      "tiers": [
       {
        "cache_read": 0.06,
        "cache_write": 0.375,
        "input": 0.3,
        "output": 2.4,
        "tier": {
         "size": 32000,
         "type": "context"
        }
       },
       {
        "cache_read": 0.12,
        "cache_write": 0.75,
        "input": 0.6,
        "output": 4.8,
        "tier": {
         "size": 128000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2025-09-23"
    },
    "qwen3.5-122b-a10b": {
     "cost": {
      "input": 0.4,
      "output": 3.2
     },
     "release_date": "2026-02-23"
    },
    "qwen3.5-27b": {
     "cost": {
      "input": 0.3,
      "output": 2.4
     },
     "release_date": "2026-02-23"
    },
    "qwen3.5-35b-a3b": {
     "cost": {
      "input": 0.25,
      "output": 2
     },
     "release_date": "2026-02-23"
    },
    "qwen3.5-397b-a17b": {
     "cost": {
      "input": 0.6,
      "output": 3.6
     },
     "release_date": "2026-02-15"
    },
    "qwen3.5-flash": {
     "cost": {
      "cache_read": 0.01,
      "cache_write": 0.125,
      "input": 0.1,
      "output": 0.4
     },
     "release_date": "2026-02-23"
    },
    "qwen3.5-omni-flash": {
     "cost": {
      "input": 0.4,
      "input_audio": 3,
      "output": 2.2,
      "output_audio": 11.9
     },
     "release_date": "2026-03-30"
    },
    "qwen3.5-omni-plus": {
     "cost": {
      "input": 1.4,
      "input_audio": 11,
      "output": 8.3,
      "output_audio": 44
     },
     "release_date": "2026-03-30"
    },
    "qwen3.5-plus": {
     "cost": {
      "cache_write": 0.5,
      "context_over_200k": {
       "cache_write": 0.625,
       "input": 0.5,
       "output": 3
      },
      "input": 0.4,
      "output": 2.4,
      "reasoning": 2.4,
      "tiers": [
       {
        "cache_write": 0.625,
        "input": 0.5,
        "output": 3,
        "tier": {
         "size": 256000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-02-16"
    },
    "qwen3.6-27b": {
     "cost": {
      "input": 0.6,
      "output": 3.6
     },
     "release_date": "2026-04-22"
    },
    "qwen3.6-35b-a3b": {
     "cost": {
      "input": 0.375,
      "output": 2.25
     },
     "release_date": "2026-04-17"
    },
    "qwen3.6-flash": {
     "cost": {
      "cache_read": 0.025,
      "cache_write": 0.3125,
      "context_over_200k": {
       "cache_read": 0.1,
       "cache_write": 1.25,
       "input": 1,
       "output": 4
      },
      "input": 0.25,
      "output": 1.5,
      "tiers": [
       {
        "cache_read": 0.1,
        "cache_write": 1.25,
        "input": 1,
        "output": 4,
        "tier": {
         "size": 256000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-04-27"
    },
    "qwen3.6-plus": {
     "cost": {
      "cache_read": 0.05,
      "cache_write": 0.625,
      "context_over_200k": {
       "cache_read": 0.2,
       "cache_write": 2.5,
       "input": 2,
       "output": 6
      },
      "input": 0.5,
      "output": 3,
      "tiers": [
       {
        "cache_read": 0.2,
        "cache_write": 2.5,
        "input": 2,
        "output": 6,
        "tier": {
         "size": 256000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-04-02"
    },
    "qwen3.7-flash": {
     "cost": {
      "cache_read": 0.006,
      "cache_write": 0.0375,
      "input": 0.03,
      "output": 0.13,
      "tiers": [
       {
        "cache_read": 0.02,
        "cache_write": 0.125,
        "input": 0.1,
        "output": 0.4,
        "tier": {
         "size": 32000,
         "type": "context"
        }
       },
       {
        "cache_read": 0.04,
        "cache_write": 0.25,
        "input": 0.2,
        "output": 0.8,
        "tier": {
         "size": 256000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-07-15"
    },
    "qwen3.7-max": {
     "cost": {
      "cache_read": 0.5,
      "cache_write": 3.125,
      "input": 2.5,
      "output": 7.5
     },
     "release_date": "2026-05-21"
    },
    "qwen3.7-plus": {
     "cost": {
      "cache_read": 0.056,
      "cache_write": 0.344,
      "context_over_200k": {
       "cache_read": 0.166,
       "cache_write": 1.032,
       "input": 0.826,
       "output": 3.301
      },
      "input": 0.276,
      "output": 1.101,
      "tiers": [
       {
        "cache_read": 0.166,
        "cache_write": 1.032,
        "input": 0.826,
        "output": 3.301,
        "tier": {
         "size": 256000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-06-02"
    },
    "qwen3.8-flash": {
     "cost": {
      "cache_read": 0.014,
      "cache_write": 0.177,
      "input": 0.113,
      "output": 0.382
     },
     "release_date": "2026-08-26"
    },
    "qwen3.8-max": {
     "cost": {
      "cache_read": 0.25,
      "cache_write": 2.5,
      "input": 2,
      "output": 6
     },
     "release_date": "2026-08-03"
    },
    "qwen3.8-omni-flash": {
     "cost": {
      "cache_read": 0.016,
      "input": 0.15,
      "output": 0.47
     },
     "release_date": "2026-09-17"
    },
    "qwen4-35b-a3b": {
     "cost": {
      "cache_read": 0.003,
      "cache_write": 0.075,
      "input": 0.06,
      "output": 0.36
     },
     "release_date": "2026-12-04"
    },
    "qwen4-max": {
     "cost": {
      "cache_read": 0.071,
      "cache_write": 1.767,
      "input": 1.413,
      "output": 4.24
     },
     "release_date": "2026-11-16"
    }
   }
  },
  "anthropic": {
   "models": {
    "claude-fable-5": {
     "cost": {
      "cache_read": 1,
      "cache_write": 12.5,
      "input": 10,
      "output": 50
     },
     "release_date": "2026-06-07"
    },
    "claude-fable-5-1": {
     "cost": {
      "cache_read": 0.25,
      "cache_write": 12.5,
      "input": 10,
      "output": 50
     },
     "release_date": "2026-09-01"
    },
    "claude-fable-5-2": {
     "cost": {
      "cache_read": 0.2,
      "cache_write": 10,
      "input": 8,
      "output": 40
     },
     "release_date": "2026-11-09"
    },
    "claude-haiku-4-5": {
     "cost": {
      "cache_read": 0.1,
      "cache_write": 1.25,
      "input": 1,
      "output": 5
     },
     "release_date": "2025-10-15"
    },
    "claude-haiku-4-5-20251001": {
     "cost": {
      "cache_read": 0.1,
      "cache_write": 1.25,
      "input": 1,
      "output": 5
     },
     "release_date": "2025-10-15"
    },
    "claude-haiku-5-5": {
     "cost": {
      "cache_read": 0.01,
      "cache_write": 0.125,
      "input": 0.1,
      "output": 0.5,
      "tiers": [
       {
        "cache_read": 0.05,
        "cache_write": 0.625,
        "input": 0.5,
        "output": 2.5,
        "tier": {
         "size": 100000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-10-07"
    },
    "claude-opus-4-5": {
     "cost": {
      "cache_read": 0.5,
      "cache_write": 6.25,
      "input": 5,
      "output": 25
     },
     "release_date": "2025-11-24"
    },
    "claude-opus-4-5-20251101": {
     "cost": {
      "cache_read": 0.5,
      "cache_write": 6.25,
      "input": 5,
      "output": 25
     },
     "release_date": "2025-11-24"
    },
    "claude-opus-4-6": {
     "cost": {
      "cache_read": 0.5,
      "cache_write": 6.25,
      "input": 5,
      "output": 25
     },
     "release_date": "2026-02-04"
    },
    "claude-opus-4-7": {
     "cost": {
      "cache_read": 0.5,
      "cache_write": 6.25,
      "input": 5,
      "output": 25
     },
     "release_date": "2026-04-14"
    },
    "claude-opus-4-8": {
     "cost": {
      "cache_read": 0.5,
      "cache_write": 6.25,
      "input": 5,
      "output": 25
     },
     "release_date": "2026-05-28"
    },
    "claude-opus-5": {
     "cost": {
      "cache_read": 0.5,
      "cache_write": 6.25,
      "input": 5,
      "output": 25
     },
     "release_date": "2026-07-24"
    },
    "claude-opus-5-5": {
     "cost": {
      "cache_read": 0.2,
      "cache_write": 5,
      "input": 4,
      "output": 20
     },
     "release_date": "2026-09-22"
    },
    "claude-opus-5-6": {
     "cost": {
      "cache_read": 0.2,
      "cache_write": 5,
      "input": 4,
      "output": 20
     },
     "release_date": "2026-12-21"
    },
    "claude-sonnet-4-6": {
     "cost": {
      "cache_read": 0.3,
      "cache_write": 3.75,
      "input": 3,
      "output": 15
     },
     "release_date": "2026-02-17"
    },
    "claude-sonnet-5": {
     "cost": {
      "cache_read": 0.2,
      "cache_write": 2.5,
      "input": 2,
      "output": 10
     },
     "release_date": "2026-06-29"
    },
    "claude-sonnet-5-5": {
     "cost": {
      "cache_read": 0.1,
      "cache_write": 2.5,
      "input": 2,
      "output": 10
     },
     "release_date": "2026-09-28"
    },
    "claude-sonnet-5-6": {
     "cost": {
      "cache_read": 0.1,
      "cache_write": 2.5,
      "input": 2,
      "output": 10
     },
     "release_date": "2026-12-21"
    }
   }
  },
  "deepseek": {
   "models": {
    "deepseek-flash": {
     "cost": {
      "cache_read": 0.003,
      "input": 0.15,
      "output": 0.6,
      "reasoning": 0.6
     },
     "release_date": "2026-12-14"
    },
    "deepseek-v4-flash": {
     "cost": {
      "cache_read": 0.003,
      "input": 0.15,
      "output": 0.6,
      "reasoning": 0.6
     },
     "release_date": "2026-12-14"
    },
    "deepseek-v4-flash-vision-exp": {
     "cost": {
      "cache_read": 0.003,
      "input": 0.15,
      "output": 0.6,
      "reasoning": 0.6
     },
     "release_date": "2026-12-14"
    },
    "deepseek-v4-pro": {
     "cost": {
      "cache_read": 0.022,
      "input": 0.66,
      "output": 1.98,
      "reasoning": 1.98
     },
     "release_date": "2026-08-13"
    }
   }
  },
  "google": {
   "models": {
    "deep-research-max-preview-04-2026": {
     "cost": {
      "cache_read": 0.2,
      "context_over_200k": {
       "cache_read": 0.4,
       "input": 4,
       "output": 18
      },
      "input": 2,
      "output": 12,
      "tiers": [
       {
        "cache_read": 0.4,
        "input": 4,
        "output": 18,
        "tier": {
         "size": 200000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-04-21"
    },
    "deep-research-preview-04-2026": {
     "cost": {
      "cache_read": 0.2,
      "context_over_200k": {
       "cache_read": 0.4,
       "input": 4,
       "output": 18
      },
      "input": 2,
      "output": 12,
      "tiers": [
       {
        "cache_read": 0.4,
        "input": 4,
        "output": 18,
        "tier": {
         "size": 200000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-04-21"
    },
    "gemini-2.5-flash": {
     "cost": {
      "cache_read": 0.03,
      "input": 0.3,
      "input_audio": 0.3,
      "output": 2.5
     },
     "release_date": "2025-06-17"
    },
    "gemini-2.5-flash-image": {
     "cost": {
      "input": 0.3,
      "output": 2.5
     },
     "release_date": "2025-10-02"
    },
    "gemini-2.5-flash-lite": {
     "cost": {
      "cache_read": 0.01,
      "input": 0.1,
      "input_audio": 0.3,
      "output": 0.4
     },
     "release_date": "2025-07-22"
    },
    "gemini-2.5-flash-preview-tts": {
     "cost": {
      "input": 0.5,
      "output": 10
     },
     "release_date": "2025-05-20"
    },
    "gemini-2.5-pro": {
     "cost": {
      "cache_read": 0.15,
      "input": 1.5,
      "input_audio": 1.5,
      "output": 7.5
     },
     "release_date": "2025-06-17"
    },
    "gemini-2.5-pro-preview-tts": {
     "cost": {
      "input": 1,
      "output": 20
     },
     "release_date": "2025-05-20"
    },
    "gemini-3-flash-preview": {
     "cost": {
      "cache_read": 0.05,
      "input": 0.5,
      "input_audio": 1,
      "output": 3
     },
     "release_date": "2025-12-17"
    },
    "gemini-3-pro-image": {
     "cost": {
      "input": 2,
      "output": 12
     },
     "release_date": "2026-05-28"
    },
    "gemini-3.1-flash-image": {
     "cost": {
      "input": 0.5,
      "output": 3
     },
     "release_date": "2026-05-28"
    },
    "gemini-3.1-flash-lite": {
     "cost": {
      "cache_read": 0.025,
      "input": 0.25,
      "input_audio": 0.5,
      "output": 1.5
     },
     "release_date": "2026-05-07"
    },
    "gemini-3.1-flash-lite-image": {
     "cost": {
      "input": 0.25,
      "output": 1.5
     },
     "release_date": "2026-06-30"
    },
    "gemini-3.1-flash-live-preview": {
     "cost": {
      "input": 0.75,
      "input_audio": 3,
      "output": 4.5,
      "output_audio": 12
     },
     "release_date": "2026-03-26"
    },
    "gemini-3.1-flash-tts-preview": {
     "cost": {
      "input": 1,
      "output": 20
     },
     "release_date": "2026-04-15"
    },
    "gemini-3.1-pro-preview": {
     "cost": {
      "cache_read": 0.2,
      "context_over_200k": {
       "cache_read": 0.4,
       "input": 4,
       "output": 18
      },
      "input": 2,
      "output": 12,
      "tiers": [
       {
        "cache_read": 0.4,
        "input": 4,
        "output": 18,
        "tier": {
         "size": 200000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-02-19"
    },
    "gemini-3.1-pro-preview-customtools": {
     "cost": {
      "cache_read": 0.2,
      "context_over_200k": {
       "cache_read": 0.4,
       "input": 4,
       "output": 18
      },
      "input": 2,
      "output": 12,
      "tiers": [
       {
        "cache_read": 0.4,
        "input": 4,
        "output": 18,
        "tier": {
         "size": 200000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-02-19"
    },
    "gemini-3.5-flash": {
     "cost": {
      "cache_read": 0.15,
      "input": 1.5,
      "input_audio": 1.5,
      "output": 7.5
     },
     "release_date": "2026-05-19"
    },
    "gemini-3.5-flash-lite": {
     "cost": {
      "cache_read": 0.03,
      "input": 0.3,
      "input_audio": 0.3,
      "output": 2.5
     },
     "release_date": "2026-07-21"
    },
    "gemini-3.5-live-translate-preview": {
     "cost": {
      "input": 3.5,
      "input_audio": 3.5,
      "output": 21,
      "output_audio": 21
     },
     "release_date": "2026-06-09"
    },
    "gemini-3.6-flash": {
     "cost": {
      "cache_read": 0.15,
      "input": 1.5,
      "input_audio": 1.5,
      "output": 7.5
     },
     "release_date": "2026-07-21"
    },
    "gemini-3.7-flash": {
     "cost": {
      "cache_read": 0.15,
      "input": 1.5,
      "input_audio": 1.5,
      "output": 7.5
     },
     "release_date": "2026-08-13"
    },
    "gemini-3.8-flash": {
     "cost": {
      "cache_read": 0.15,
      "input": 1.5,
      "input_audio": 1.5,
      "output": 7.5
     },
     "release_date": "2026-09-02"
    },
    "gemini-4-argon": {
     "cost": {
      "cache_read": 0.2,
      "input": 4,
      "input_audio": 4,
      "output": 20
     },
     "release_date": "2026-10-13"
    },
    "gemini-4-carbon": {
     "cost": {
      "cache_read": 0.2,
      "input": 4,
      "input_audio": 4,
      "output": 20
     },
     "release_date": "2026-11-10"
    },
    "gemini-4-hydrogen": {
     "cost": {
      "cache_read": 0.075,
      "input": 1.5,
      "input_audio": 1.5,
      "output": 7.5
     },
     "release_date": "2026-11-12"
    },
    "gemini-4-neon": {
     "cost": {
      "cache_read": 0.15,
      "input": 3,
      "input_audio": 3,
      "output": 15
     },
     "release_date": "2026-11-18"
    },
    "gemini-embedding-001": {
     "cost": {
      "input": 0.15,
      "output": 0
     },
     "release_date": "2025-07-14"
    },
    "gemini-embedding-2": {
     "cost": {
      "input": 0.2,
      "input_audio": 6.5,
      "output": 0
     },
     "release_date": "2026-04-22"
    },
    "gemini-flash-latest": {
     "cost": {
      "cache_read": 0.15,
      "input": 1.5,
      "input_audio": 1.5,
      "output": 7.5
     },
     "release_date": "2026-09-02"
    },
    "gemini-flash-lite-latest": {
     "cost": {
      "cache_read": 0.03,
      "input": 0.3,
      "input_audio": 0.3,
      "output": 2.5
     },
     "release_date": "2026-07-21"
    },
    "gemini-helium": {
     "cost": {
      "cache_read": 0.075,
      "input": 1.5,
      "input_audio": 1.5,
      "output": 7.5
     },
     "release_date": "2026-12-18"
    },
    "gemini-pro-latest": {
     "cost": {
      "cache_read": 0.2,
      "context_over_200k": {
       "cache_read": 0.4,
       "input": 4,
       "output": 18
      },
      "input": 2,
      "output": 12,
      "tiers": [
       {
        "cache_read": 0.4,
        "input": 4,
        "output": 18,
        "tier": {
         "size": 200000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-02-19"
    },
    "gemma-4-26b-a4b-it": {
     "cost": {
      "input": 0,
      "output": 0
     },
     "release_date": "2026-04-02"
    },
    "gemma-4-31b-it": {
     "cost": {
      "input": 0,
      "output": 0
     },
     "release_date": "2026-04-02"
    }
   }
  },
  "mistral": {
   "models": {
    "codestral-2508": {
     "cost": {
      "cache_read": 0.03,
      "input": 0.3,
      "output": 0.9
     },
     "release_date": "2025-07-30"
    },
    "codestral-latest": {
     "cost": {
      "cache_read": 0.03,
      "input": 0.3,
      "output": 0.9
     },
     "release_date": "2024-05-29"
    },
    "deepseek-v4-1-flash-1017": {
     "cost": {
      "cache_read": 0.007,
      "input": 0.3,
      "output": 1.2
     },
     "release_date": "2026-10-17"
    },
    "magistral-medium-latest": {
     "cost": {
      "cache_read": 0.15,
      "input": 1.5,
      "output": 7.5
     },
     "release_date": "2026-04-28"
    },
    "ministral-14b-2512": {
     "cost": {
      "cache_read": 0.02,
      "input": 0.2,
      "output": 0.2
     },
     "release_date": "2025-12-02"
    },
    "ministral-14b-latest": {
     "cost": {
      "cache_read": 0.02,
      "input": 0.2,
      "output": 0.2
     },
     "release_date": "2025-12-02"
    },
    "ministral-3b-2512": {
     "cost": {
      "cache_read": 0.01,
      "input": 0.1,
      "output": 0.1
     },
     "release_date": "2025-12-02"
    },
    "ministral-3b-latest": {
     "cost": {
      "cache_read": 0.01,
      "input": 0.1,
      "output": 0.1
     },
     "release_date": "2025-12-02"
    },
    "ministral-8b-2512": {
     "cost": {
      "cache_read": 0.015,
      "input": 0.15,
      "output": 0.15
     },
     "release_date": "2025-12-02"
    },
    "ministral-8b-latest": {
     "cost": {
      "cache_read": 0.015,
      "input": 0.15,
      "output": 0.15
     },
     "release_date": "2025-12-02"
    },
    "mistral-5-flash": {
     "cost": {
      "cache_read": 0.025,
      "input": 0.21,
      "output": 0.6
     },
     "release_date": "2026-12-17"
    },
    "mistral-5-nano": {
     "cost": {
      "cache_read": 0.0125,
      "input": 0.105,
      "output": 0.3
     },
     "release_date": "2026-12-17"
    },
    "mistral-embed": {
     "cost": {
      "cache_read": 0.01,
      "input": 0.1,
      "output": 0
     },
     "release_date": "2023-12-11"
    },
    "mistral-large-2512": {
     "cost": {
      "cache_read": 0.05,
      "input": 0.5,
      "output": 1.5
     },
     "release_date": "2025-12-02"
    },
    "mistral-large-4": {
     "cost": {
      "cache_read": 0.07,
      "input": 0.7,
      "output": 2.1
     },
     "release_date": "2026-10-05"
    },
    "mistral-large-latest": {
     "cost": {
      "cache_read": 0.07,
      "input": 0.7,
      "output": 2.1
     },
     "release_date": "2026-10-05"
    },
    "mistral-medium-2604": {
     "cost": {
      "cache_read": 0.15,
      "input": 1.5,
      "output": 7.5
     },
     "release_date": "2026-04-28"
    },
    "mistral-medium-latest": {
     "cost": {
      "cache_read": 0.15,
      "input": 1.5,
      "output": 7.5
     },
     "release_date": "2026-04-28"
    },
    "mistral-small-2603": {
     "cost": {
      "cache_read": 0.015,
      "input": 0.15,
      "output": 0.6
     },
     "release_date": "2026-03-16"
    },
    "mistral-small-latest": {
     "cost": {
      "cache_read": 0.015,
      "input": 0.15,
      "output": 0.6
     },
     "release_date": "2026-03-16"
    },
    "voxtral-small-2507": {
     "cost": {
      "cache_read": 0.01,
      "input": 0.1,
      "output": 0.3
     },
     "release_date": "2025-07-15"
    },
    "voxtral-small-latest": {
     "cost": {
      "cache_read": 0.01,
      "input": 0.1,
      "output": 0.3
     },
     "release_date": "2025-07-15"
    },
    "zai-glm-5-3": {
     "cost": {
      "cache_read": 0.14,
      "input": 1.4,
      "output": 4.4
     },
     "release_date": "2026-08-14"
    },
    "zai-glm-5-3-flash": {
     "cost": {
      "cache_read": 0.03,
      "input": 0.15,
      "output": 0.5
     },
     "release_date": "2026-08-26"
    },
    "zai-glm-5-4": {
     "cost": {
      "cache_read": 0.18,
      "input": 1.4,
      "output": 4.4
     },
     "release_date": "2026-11-23"
    }
   }
  },
  "moonshotai": {
   "models": {
    "kimi-k2.6": {
     "cost": {
      "cache_read": 0.16,
      "input": 0.95,
      "output": 4
     },
     "release_date": "2026-04-20"
    },
    "kimi-k2.7-code": {
     "cost": {
      "cache_read": 0.19,
      "input": 0.95,
      "output": 4
     },
     "release_date": "2026-06-12"
    },
    "kimi-k2.7-code-highspeed": {
     "cost": {
      "cache_read": 0.38,
      "input": 1.9,
      "output": 8
     },
     "release_date": "2026-06-12"
    },
    "kimi-k3": {
     "cost": {
      "cache_read": 0.3,
      "cache_write": 3,
      "input": 3,
      "output": 15
     },
     "release_date": "2026-07-16"
    },
    "kimi-k3.1-pro": {
     "cost": {
      "cache_read": 0.2,
      "cache_write": 2,
      "input": 2,
      "output": 10
     },
     "release_date": "2026-10-23"
    },
    "kimi-k3.1-pro-highspeed": {
     "cost": {
      "cache_read": 0.2,
      "cache_write": 4,
      "input": 4,
      "output": 20
     },
     "release_date": "2026-10-23"
    }
   }
  },
  "openai": {
   "models": {
    "gpt-4.1": {
     "cost": {
      "cache_read": 0.5,
      "input": 2,
      "output": 8
     },
     "release_date": "2025-04-14"
    },
    "gpt-4.1-mini": {
     "cost": {
      "cache_read": 0.1,
      "input": 0.4,
      "output": 1.6
     },
     "release_date": "2025-04-14"
    },
    "gpt-4o": {
     "cost": {
      "cache_read": 1.25,
      "input": 2.5,
      "output": 10
     },
     "release_date": "2024-05-13"
    },
    "gpt-4o-2024-08-06": {
     "cost": {
      "cache_read": 1.25,
      "input": 2.5,
      "output": 10
     },
     "release_date": "2024-08-06"
    },
    "gpt-4o-2024-11-20": {
     "cost": {
      "cache_read": 1.25,
      "input": 2.5,
      "output": 10
     },
     "release_date": "2024-11-20"
    },
    "gpt-4o-mini": {
     "cost": {
      "cache_read": 0.075,
      "input": 0.15,
      "output": 0.6
     },
     "release_date": "2024-07-18"
    },
    "gpt-5.1": {
     "cost": {
      "cache_read": 0.125,
      "input": 1.25,
      "output": 10
     },
     "release_date": "2025-11-13"
    },
    "gpt-5.2": {
     "cost": {
      "cache_read": 0.175,
      "input": 1.75,
      "output": 14
     },
     "release_date": "2025-12-11"
    },
    "gpt-5.2-pro": {
     "cost": {
      "input": 21,
      "output": 168
     },
     "release_date": "2025-12-11"
    },
    "gpt-5.3-codex": {
     "cost": {
      "cache_read": 0.175,
      "input": 1.75,
      "output": 14
     },
     "release_date": "2026-02-05"
    },
    "gpt-5.4": {
     "cost": {
      "cache_read": 0.25,
      "context_over_200k": {
       "cache_read": 0.5,
       "input": 5,
       "output": 22.5
      },
      "input": 2.5,
      "output": 15,
      "tiers": [
       {
        "cache_read": 0.5,
        "input": 5,
        "output": 22.5,
        "tier": {
         "size": 272000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-03-05"
    },
    "gpt-5.4-mini": {
     "cost": {
      "cache_read": 0.075,
      "input": 0.75,
      "output": 4.5
     },
     "release_date": "2026-03-17"
    },
    "gpt-5.4-nano": {
     "cost": {
      "cache_read": 0.02,
      "input": 0.2,
      "output": 1.25
     },
     "release_date": "2026-03-17"
    },
    "gpt-5.4-pro": {
     "cost": {
      "context_over_200k": {
       "input": 60,
       "output": 270
      },
      "input": 30,
      "output": 180,
      "tiers": [
       {
        "input": 60,
        "output": 270,
        "tier": {
         "size": 272000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-03-05"
    },
    "gpt-5.5": {
     "cost": {
      "cache_read": 0.5,
      "context_over_200k": {
       "cache_read": 1,
       "input": 10,
       "output": 45
      },
      "input": 5,
      "output": 30,
      "tiers": [
       {
        "cache_read": 1,
        "input": 10,
        "output": 45,
        "tier": {
         "size": 272000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-04-23"
    },
    "gpt-5.5-pro": {
     "cost": {
      "context_over_200k": {
       "input": 60,
       "output": 270
      },
      "input": 30,
      "output": 180,
      "tiers": [
       {
        "input": 60,
        "output": 270,
        "tier": {
         "size": 272000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-04-23"
    },
    "gpt-5.6": {
     "cost": {
      "cache_read": 0.5,
      "cache_write": 6.25,
      "context_over_200k": {
       "cache_read": 1,
       "cache_write": 12.5,
       "input": 10,
       "output": 45
      },
      "input": 5,
      "output": 30,
      "tiers": [
       {
        "cache_read": 1,
        "cache_write": 12.5,
        "input": 10,
        "output": 45,
        "tier": {
         "size": 272000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-07-09"
    },
    "gpt-5.6-luna": {
     "cost": {
      "cache_read": 0.02,
      "cache_write": 0.25,
      "context_over_200k": {
       "cache_read": 0.04,
       "cache_write": 0.5,
       "input": 0.4,
       "output": 1.8
      },
      "input": 0.2,
      "output": 1.2,
      "tiers": [
       {
        "cache_read": 0.04,
        "cache_write": 0.5,
        "input": 0.4,
        "output": 1.8,
        "tier": {
         "size": 272000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-07-09"
    },
    "gpt-5.6-sol": {
     "cost": {
      "cache_read": 0.5,
      "cache_write": 6.25,
      "context_over_200k": {
       "cache_read": 1,
       "cache_write": 12.5,
       "input": 10,
       "output": 45
      },
      "input": 5,
      "output": 30,
      "tiers": [
       {
        "cache_read": 1,
        "cache_write": 12.5,
        "input": 10,
        "output": 45,
        "tier": {
         "size": 272000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-07-09"
    },
    "gpt-5.6-terra": {
     "cost": {
      "cache_read": 0.2,
      "cache_write": 2.5,
      "context_over_200k": {
       "cache_read": 0.4,
       "cache_write": 5,
       "input": 4,
       "output": 18
      },
      "input": 2,
      "output": 12,
      "tiers": [
       {
        "cache_read": 0.4,
        "cache_write": 5,
        "input": 4,
        "output": 18,
        "tier": {
         "size": 272000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-07-09"
    },
    "gpt-6-astra": {
     "cost": {
      "cache_read": 1,
      "cache_write": 12.5,
      "context_over_200k": {
       "cache_read": 2,
       "cache_write": 25,
       "input": 20,
       "output": 75
      },
      "input": 10,
      "output": 50,
      "tiers": [
       {
        "cache_read": 2,
        "cache_write": 25,
        "input": 20,
        "output": 75,
        "tier": {
         "size": 272000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-09-04"
    },
    "gpt-6-astra-healthcare": {
     "cost": {
      "cache_read": 1,
      "context_over_200k": {
       "cache_read": 2,
       "input": 20,
       "output": 75
      },
      "input": 10,
      "output": 50,
      "tiers": [
       {
        "cache_read": 2,
        "input": 20,
        "output": 75,
        "tier": {
         "size": 272000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-11-24"
    },
    "gpt-6-luna": {
     "cost": {
      "cache_read": 0.01,
      "cache_write": 0.125,
      "context_over_200k": {
       "cache_read": 0.02,
       "cache_write": 0.25,
       "input": 0.2,
       "output": 0.75
      },
      "input": 0.1,
      "output": 0.5,
      "tiers": [
       {
        "cache_read": 0.02,
        "cache_write": 0.25,
        "input": 0.2,
        "output": 0.75,
        "tier": {
         "size": 272000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-09-22"
    },
    "gpt-6-luna-healthcare": {
     "cost": {
      "cache_read": 0.01,
      "cache_write": 0.125,
      "context_over_200k": {
       "cache_read": 0.02,
       "cache_write": 0.25,
       "input": 0.2,
       "output": 0.75
      },
      "input": 0.1,
      "output": 0.5,
      "tiers": [
       {
        "cache_read": 0.02,
        "cache_write": 0.25,
        "input": 0.2,
        "output": 0.75,
        "tier": {
         "size": 272000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-12-11"
    },
    "gpt-6-sol": {
     "cost": {
      "cache_read": 0.2,
      "cache_write": 2.5,
      "context_over_200k": {
       "cache_read": 0.4,
       "cache_write": 5,
       "input": 4,
       "output": 15
      },
      "input": 2,
      "output": 10,
      "tiers": [
       {
        "cache_read": 0.4,
        "cache_write": 5,
        "input": 4,
        "output": 15,
        "tier": {
         "size": 272000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-09-22"
    },
    "gpt-6.1-sol": {
     "cost": {
      "cache_read": 0.1,
      "cache_write": 2.5,
      "context_over_200k": {
       "cache_read": 0.2,
       "cache_write": 5,
       "input": 4,
       "output": 15
      },
      "input": 2,
      "output": 10,
      "tiers": [
       {
        "cache_read": 0.2,
        "cache_write": 5,
        "input": 4,
        "output": 15,
        "tier": {
         "size": 272000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-09-29"
    },
    "gpt-6.1-sol-healthcare": {
     "cost": {
      "cache_read": 0.1,
      "context_over_200k": {
       "cache_read": 0.2,
       "input": 4,
       "output": 15
      },
      "input": 2,
      "output": 10,
      "tiers": [
       {
        "cache_read": 0.2,
        "input": 4,
        "output": 15,
        "tier": {
         "size": 272000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-11-24"
    },
    "gpt-6.1-terra": {
     "cost": {
      "cache_read": 0.05,
      "cache_write": 1.25,
      "context_over_200k": {
       "cache_read": 0.1,
       "cache_write": 2.5,
       "input": 2,
       "output": 7.5
      },
      "input": 1,
      "output": 5,
      "tiers": [
       {
        "cache_read": 0.1,
        "cache_write": 2.5,
        "input": 2,
        "output": 7.5,
        "tier": {
         "size": 272000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-10-26"
    },
    "gpt-6.1-terra-healthcare": {
     "cost": {
      "cache_read": 0.05,
      "cache_write": 1.25,
      "context_over_200k": {
       "cache_read": 0.1,
       "cache_write": 2.5,
       "input": 2,
       "output": 7.5
      },
      "input": 1,
      "output": 5,
      "tiers": [
       {
        "cache_read": 0.1,
        "cache_write": 2.5,
        "input": 2,
        "output": 7.5,
        "tier": {
         "size": 272000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-12-11"
    },
    "gpt-6.2-astra": {
     "cost": {
      "cache_read": 0.4,
      "cache_write": 10,
      "context_over_200k": {
       "cache_read": 0.8,
       "cache_write": 20,
       "input": 16,
       "output": 60
      },
      "input": 8,
      "output": 40,
      "tiers": [
       {
        "cache_read": 0.8,
        "cache_write": 20,
        "input": 16,
        "output": 60,
        "tier": {
         "size": 272000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-11-17"
    },
    "gpt-6.2-astra-healthcare": {
     "cost": {
      "cache_read": 0.4,
      "cache_write": 10,
      "context_over_200k": {
       "cache_read": 0.8,
       "cache_write": 20,
       "input": 16,
       "output": 60
      },
      "input": 8,
      "output": 40,
      "tiers": [
       {
        "cache_read": 0.8,
        "cache_write": 20,
        "input": 16,
        "output": 60,
        "tier": {
         "size": 272000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-11-24"
    },
    "gpt-6.2-sol": {
     "cost": {
      "cache_read": 0.1,
      "cache_write": 2.5,
      "context_over_200k": {
       "cache_read": 0.2,
       "cache_write": 5,
       "input": 4,
       "output": 15
      },
      "input": 2,
      "output": 10,
      "tiers": [
       {
        "cache_read": 0.2,
        "cache_write": 5,
        "input": 4,
        "output": 15,
        "tier": {
         "size": 272000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-11-17"
    },
    "gpt-6.2-sol-healthcare": {
     "cost": {
      "cache_read": 0.1,
      "cache_write": 2.5,
      "context_over_200k": {
       "cache_read": 0.2,
       "cache_write": 5,
       "input": 4,
       "output": 15
      },
      "input": 2,
      "output": 10,
      "tiers": [
       {
        "cache_read": 0.2,
        "cache_write": 5,
        "input": 4,
        "output": 15,
        "tier": {
         "size": 272000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-11-24"
    },
    "gpt-6.3-astra": {
     "cost": {
      "cache_read": 0.4,
      "cache_write": 10,
      "context_over_200k": {
       "cache_read": 0.8,
       "cache_write": 20,
       "input": 16,
       "output": 60
      },
      "input": 8,
      "input_audio": 8,
      "output": 40,
      "tiers": [
       {
        "cache_read": 0.8,
        "cache_write": 20,
        "input": 16,
        "output": 60,
        "tier": {
         "size": 272000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-12-11"
    },
    "gpt-6.3-astra-healthcare": {
     "cost": {
      "cache_read": 0.4,
      "cache_write": 10,
      "context_over_200k": {
       "cache_read": 0.8,
       "cache_write": 20,
       "input": 16,
       "output": 60
      },
      "input": 8,
      "output": 40,
      "tiers": [
       {
        "cache_read": 0.8,
        "cache_write": 20,
        "input": 16,
        "output": 60,
        "tier": {
         "size": 272000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-12-11"
    },
    "gpt-daybreak-blue-latest": {
     "cost": {
      "cache_read": 0.5,
      "cache_write": 6.25,
      "context_over_200k": {
       "cache_read": 1,
       "cache_write": 12.5,
       "input": 10,
       "output": 45
      },
      "input": 5,
      "output": 30,
      "tiers": [
       {
        "cache_read": 1,
        "cache_write": 12.5,
        "input": 10,
        "output": 45,
        "tier": {
         "size": 272000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-08-07"
    },
    "gpt-daybreak-red-latest": {
     "cost": {
      "cache_read": 1.25,
      "cache_write": 15.625,
      "input": 12.5,
      "output": 75
     },
     "release_date": "2026-08-07"
    },
    "text-embedding-3-large": {
     "cost": {
      "input": 0.13,
      "output": 0
     },
     "release_date": "2024-01-25"
    },
    "text-embedding-3-small": {
     "cost": {
      "input": 0.02,
      "output": 0
     },
     "release_date": "2024-01-25"
    },
    "text-embedding-ada-002": {
     "cost": {
      "input": 0.1,
      "output": 0
     },
     "release_date": "2022-12-15"
    }
   }
  },
  "xai": {
   "models": {
    "grok-4.20-0309-non-reasoning": {
     "cost": {
      "cache_read": 0.2,
      "context_over_200k": {
       "cache_read": 0.4,
       "input": 2.5,
       "output": 5
      },
      "input": 1.25,
      "output": 2.5,
      "tiers": [
       {
        "cache_read": 0.4,
        "input": 2.5,
        "output": 5,
        "tier": {
         "size": 200000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-03-09"
    },
    "grok-4.20-0309-reasoning": {
     "cost": {
      "cache_read": 0.2,
      "context_over_200k": {
       "cache_read": 0.4,
       "input": 2.5,
       "output": 5
      },
      "input": 1.25,
      "output": 2.5,
      "tiers": [
       {
        "cache_read": 0.4,
        "input": 2.5,
        "output": 5,
        "tier": {
         "size": 200000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-03-09"
    },
    "grok-4.20-multi-agent-0309": {
     "cost": {
      "cache_read": 0.2,
      "context_over_200k": {
       "cache_read": 0.4,
       "input": 2.5,
       "output": 5
      },
      "input": 1.25,
      "output": 2.5,
      "tiers": [
       {
        "cache_read": 0.4,
        "input": 2.5,
        "output": 5,
        "tier": {
         "size": 200000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-03-09"
    },
    "grok-4.3": {
     "cost": {
      "cache_read": 0.2,
      "context_over_200k": {
       "cache_read": 0.4,
       "input": 2.5,
       "output": 5
      },
      "input": 1.25,
      "output": 2.5,
      "tiers": [
       {
        "cache_read": 0.4,
        "input": 2.5,
        "output": 5,
        "tier": {
         "size": 200000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-04-17"
    },
    "grok-4.5": {
     "cost": {
      "cache_read": 0.3,
      "context_over_200k": {
       "cache_read": 0.6,
       "input": 4,
       "output": 12
      },
      "input": 2,
      "output": 6,
      "tiers": [
       {
        "cache_read": 0.6,
        "input": 4,
        "output": 12,
        "tier": {
         "size": 200000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-07-08"
    },
    "grok-4.6": {
     "cost": {
      "cache_read": 0.5,
      "context_over_200k": {
       "cache_read": 1,
       "input": 4,
       "output": 12
      },
      "input": 2,
      "output": 6,
      "tiers": [
       {
        "cache_read": 1,
        "input": 4,
        "output": 12,
        "tier": {
         "size": 200000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-08-12"
    },
    "grok-4.7": {
     "cost": {
      "cache_read": 0.5,
      "context_over_200k": {
       "cache_read": 1,
       "input": 4,
       "output": 12
      },
      "input": 2,
      "output": 6,
      "tiers": [
       {
        "cache_read": 1,
        "input": 4,
        "output": 12,
        "tier": {
         "size": 200000,
         "type": "context"
        }
       }
      ]
     },
     "release_date": "2026-09-21"
    }
   }
  },
  "zai": {
   "models": {
    "glm-4-32b-0414-128k": {
     "cost": {
      "input": 0.1,
      "output": 0.1
     },
     "release_date": "2025-04-14"
    },
    "glm-4.5": {
     "cost": {
      "cache_read": 0.11,
      "cache_write": 0,
      "input": 0.6,
      "output": 2.2
     },
     "release_date": "2025-07-28"
    },
    "glm-4.5-air": {
     "cost": {
      "cache_read": 0.03,
      "cache_write": 0,
      "input": 0.2,
      "output": 1.1
     },
     "release_date": "2025-07-28"
    },
    "glm-4.5-flash": {
     "cost": {
      "cache_read": 0,
      "cache_write": 0,
      "input": 0,
      "output": 0
     },
     "release_date": "2025-07-28"
    },
    "glm-4.5v": {
     "cost": {
      "cache_read": 0.11,
      "cache_write": 0,
      "input": 0.6,
      "output": 1.8
     },
     "release_date": "2025-08-11"
    },
    "glm-4.6": {
     "cost": {
      "cache_read": 0.11,
      "cache_write": 0,
      "input": 0.6,
      "output": 2.2
     },
     "release_date": "2025-09-30"
    },
    "glm-4.6v": {
     "cost": {
      "cache_read": 0.05,
      "cache_write": 0,
      "input": 0.3,
      "output": 0.9
     },
     "release_date": "2025-12-08"
    },
    "glm-4.6v-flash": {
     "cost": {
      "cache_read": 0,
      "cache_write": 0,
      "input": 0,
      "output": 0
     },
     "release_date": "2025-12-08"
    },
    "glm-4.7": {
     "cost": {
      "cache_read": 0.11,
      "cache_write": 0,
      "input": 0.6,
      "output": 2.2
     },
     "release_date": "2025-12-22"
    },
    "glm-4.7-flash": {
     "cost": {
      "cache_read": 0,
      "cache_write": 0,
      "input": 0,
      "output": 0
     },
     "release_date": "2026-01-19"
    },
    "glm-4.7-flashx": {
     "cost": {
      "cache_read": 0.01,
      "cache_write": 0,
      "input": 0.07,
      "output": 0.4
     },
     "release_date": "2026-01-19"
    },
    "glm-5": {
     "cost": {
      "cache_read": 0.2,
      "cache_write": 0,
      "input": 1,
      "output": 3.2
     },
     "release_date": "2026-02-12"
    },
    "glm-5-turbo": {
     "cost": {
      "cache_read": 0.24,
      "cache_write": 0,
      "input": 1.2,
      "output": 4
     },
     "release_date": "2026-03-15"
    },
    "glm-5.1": {
     "cost": {
      "cache_read": 0.26,
      "cache_write": 0,
      "input": 1.4,
      "output": 4.4
     },
     "release_date": "2026-04-07"
    },
    "glm-5.2": {
     "cost": {
      "cache_read": 0.26,
      "cache_write": 0,
      "input": 1.4,
      "output": 4.4
     },
     "release_date": "2026-06-16"
    },
    "glm-5.3": {
     "cost": {
      "cache_read": 0.26,
      "cache_write": 0,
      "input": 1.4,
      "output": 4.4
     },
     "release_date": "2026-08-14"
    },
    "glm-5.3-flash": {
     "cost": {
      "cache_read": 0.03,
      "cache_write": 0,
      "input": 0.15,
      "output": 0.5
     },
     "release_date": "2026-08-26"
    },
    "glm-5.3-flashx": {
     "cost": {
      "cache_read": 0.075,
      "cache_write": 0,
      "input": 0.37,
      "output": 1.25
     },
     "release_date": "2026-09-18"
    },
    "glm-5.3-flashx-legal": {
     "cost": {
      "cache_read": 0.075,
      "cache_write": 0,
      "input": 0.37,
      "output": 1.25
     },
     "release_date": "2026-11-02"
    },
    "glm-5.4": {
     "cost": {
      "cache_read": 0.26,
      "cache_write": 0,
      "input": 1.4,
      "output": 4.4
     },
     "release_date": "2026-11-23"
    },
    "glm-5v-turbo": {
     "cost": {
      "cache_read": 0.24,
      "cache_write": 0,
      "input": 1.2,
      "output": 4
     },
     "release_date": "2026-04-02"
    }
   }
  }
 },
 "official": {
  "checked": "2026-12-27",
  "models": {
   "claude-fable-5": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 1.0,
     "cacheWrite1h": 20.0,
     "cacheWrite5m": 12.5,
     "input": 10.0,
     "output": 50.0
    },
    "provider": "anthropic",
    "region": true,
    "url": "https://platform.claude.com/docs/en/about-claude/pricing"
   },
   "claude-fable-5-1": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 0.25,
     "cacheWrite1h": 20.0,
     "cacheWrite5m": 12.5,
     "input": 10.0,
     "output": 50.0
    },
    "provider": "anthropic",
    "region": true,
    "url": "https://platform.claude.com/docs/en/about-claude/pricing"
   },
   "claude-fable-5-2": {
    "date": "2026-12-27",
    "modes": {
     "fast": [
      {
       "factor": 2.0,
       "long": true
      }
     ]
    },
    "price": {
     "cacheRead": 0.2,
     "cacheWrite1h": 16.0,
     "cacheWrite5m": 10.0,
     "input": 8.0,
     "output": 40.0
    },
    "provider": "anthropic",
    "region": true,
    "url": "https://platform.claude.com/docs/en/about-claude/pricing"
   },
   "claude-haiku-4-5": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 0.1,
     "cacheWrite1h": 2.0,
     "cacheWrite5m": 1.25,
     "input": 1.0,
     "output": 5.0
    },
    "provider": "anthropic",
    "region": false,
    "url": "https://platform.claude.com/docs/en/about-claude/pricing"
   },
   "claude-haiku-5-5": {
    "date": "2026-12-27",
    "long": {
     "cacheRead": 0.05,
     "cacheWrite1h": 1.0,
     "cacheWrite5m": 0.625,
     "input": 0.5,
     "output": 2.5
    },
    "price": {
     "cacheRead": 0.01,
     "cacheWrite1h": 0.2,
     "cacheWrite5m": 0.125,
     "input": 0.1,
     "output": 0.5
    },
    "provider": "anthropic",
    "region": true,
    "threshold": 100000,
    "url": "https://platform.claude.com/docs/en/about-claude/pricing"
   },
   "claude-mythos-5": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 1.0,
     "cacheWrite1h": 20.0,
     "cacheWrite5m": 12.5,
     "input": 10.0,
     "output": 50.0
    },
    "provider": "anthropic",
    "region": true,
    "url": "https://platform.claude.com/docs/en/about-claude/pricing"
   },
   "claude-mythos-5-1": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 0.25,
     "cacheWrite1h": 20.0,
     "cacheWrite5m": 12.5,
     "input": 10.0,
     "output": 50.0
    },
    "provider": "anthropic",
    "region": true,
    "url": "https://platform.claude.com/docs/en/about-claude/pricing"
   },
   "claude-mythos-5-2": {
    "date": "2026-12-27",
    "modes": {
     "fast": [
      {
       "factor": 2.0,
       "long": true
      }
     ]
    },
    "price": {
     "cacheRead": 0.2,
     "cacheWrite1h": 16.0,
     "cacheWrite5m": 10.0,
     "input": 8.0,
     "output": 40.0
    },
    "provider": "anthropic",
    "region": true,
    "url": "https://platform.claude.com/docs/en/about-claude/pricing"
   },
   "claude-opus-4": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 1.5,
     "cacheWrite1h": 30.0,
     "cacheWrite5m": 18.75,
     "input": 15.0,
     "output": 75.0
    },
    "provider": "anthropic",
    "region": false,
    "url": "https://platform.claude.com/docs/en/about-claude/pricing"
   },
   "claude-opus-4-1": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 1.5,
     "cacheWrite1h": 30.0,
     "cacheWrite5m": 18.75,
     "input": 15.0,
     "output": 75.0
    },
    "provider": "anthropic",
    "region": false,
    "url": "https://platform.claude.com/docs/en/about-claude/pricing"
   },
   "claude-opus-4-5": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 0.5,
     "cacheWrite1h": 10.0,
     "cacheWrite5m": 6.25,
     "input": 5.0,
     "output": 25.0
    },
    "provider": "anthropic",
    "region": false,
    "url": "https://platform.claude.com/docs/en/about-claude/pricing"
   },
   "claude-opus-4-6": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 0.5,
     "cacheWrite1h": 10.0,
     "cacheWrite5m": 6.25,
     "input": 5.0,
     "output": 25.0
    },
    "provider": "anthropic",
    "region": true,
    "url": "https://platform.claude.com/docs/en/about-claude/pricing"
   },
   "claude-opus-4-7": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 0.5,
     "cacheWrite1h": 10.0,
     "cacheWrite5m": 6.25,
     "input": 5.0,
     "output": 25.0
    },
    "provider": "anthropic",
    "region": true,
    "url": "https://platform.claude.com/docs/en/about-claude/pricing"
   },
   "claude-opus-4-8": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 0.5,
     "cacheWrite1h": 10.0,
     "cacheWrite5m": 6.25,
     "input": 5.0,
     "output": 25.0
    },
    "provider": "anthropic",
    "region": true,
    "url": "https://platform.claude.com/docs/en/about-claude/pricing"
   },
   "claude-opus-5": {
    "date": "2026-12-27",
    "modes": {
     "fast": [
      {
       "factor": 2.0,
       "long": true
      }
     ]
    },
    "price": {
     "cacheRead": 0.5,
     "cacheWrite1h": 10.0,
     "cacheWrite5m": 6.25,
     "input": 5.0,
     "output": 25.0
    },
    "provider": "anthropic",
    "region": true,
    "url": "https://platform.claude.com/docs/en/about-claude/pricing"
   },
   "claude-opus-5-5": {
    "date": "2026-12-27",
    "modes": {
     "fast": [
      {
       "factor": 2.0,
       "long": true
      }
     ]
    },
    "price": {
     "cacheRead": 0.2,
     "cacheWrite1h": 8.0,
     "cacheWrite5m": 5.0,
     "input": 4.0,
     "output": 20.0
    },
    "provider": "anthropic",
    "region": true,
    "url": "https://platform.claude.com/docs/en/about-claude/pricing"
   },
   "claude-opus-5-6": {
    "date": "2026-12-27",
    "modes": {
     "fast": [
      {
       "factor": 2.0,
       "long": true
      }
     ]
    },
    "price": {
     "cacheRead": 0.2,
     "cacheWrite1h": 8.0,
     "cacheWrite5m": 5.0,
     "input": 4.0,
     "output": 20.0
    },
    "provider": "anthropic",
    "region": true,
    "url": "https://platform.claude.com/docs/en/about-claude/pricing"
   },
   "claude-sonnet-4": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 0.3,
     "cacheWrite1h": 6.0,
     "cacheWrite5m": 3.75,
     "input": 3.0,
     "output": 15.0
    },
    "provider": "anthropic",
    "region": false,
    "url": "https://platform.claude.com/docs/en/about-claude/pricing"
   },
   "claude-sonnet-4-5": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 0.3,
     "cacheWrite1h": 6.0,
     "cacheWrite5m": 3.75,
     "input": 3.0,
     "output": 15.0
    },
    "provider": "anthropic",
    "region": false,
    "url": "https://platform.claude.com/docs/en/about-claude/pricing"
   },
   "claude-sonnet-4-6": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 0.3,
     "cacheWrite1h": 6.0,
     "cacheWrite5m": 3.75,
     "input": 3.0,
     "output": 15.0
    },
    "provider": "anthropic",
    "region": true,
    "url": "https://platform.claude.com/docs/en/about-claude/pricing"
   },
   "claude-sonnet-5": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 0.2,
     "cacheWrite1h": 4.0,
     "cacheWrite5m": 2.5,
     "input": 2.0,
     "output": 10.0
    },
    "provider": "anthropic",
    "region": true,
    "url": "https://platform.claude.com/docs/en/about-claude/pricing"
   },
   "claude-sonnet-5-5": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 0.1,
     "cacheWrite1h": 4.0,
     "cacheWrite5m": 2.5,
     "input": 2.0,
     "output": 10.0
    },
    "provider": "anthropic",
    "region": true,
    "url": "https://platform.claude.com/docs/en/about-claude/pricing"
   },
   "claude-sonnet-5-6": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 0.1,
     "cacheWrite1h": 4.0,
     "cacheWrite5m": 2.5,
     "input": 2.0,
     "output": 10.0
    },
    "provider": "anthropic",
    "region": true,
    "url": "https://platform.claude.com/docs/en/about-claude/pricing"
   },
   "gpt-4.1": {
    "date": "2026-12-27",
    "modes": {
     "fast": [
      {
       "factor": 1.75,
       "long": false
      }
     ]
    },
    "price": {
     "cacheRead": 0.5,
     "input": 2.0,
     "output": 8.0
    },
    "provider": "openai",
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-4.1-mini": {
    "date": "2026-12-27",
    "modes": {
     "fast": [
      {
       "factor": 1.75,
       "long": false
      }
     ]
    },
    "price": {
     "cacheRead": 0.1,
     "input": 0.4,
     "output": 1.6
    },
    "provider": "openai",
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-4o": {
    "date": "2026-12-27",
    "modes": {
     "fast": [
      {
       "factor": 1.7,
       "long": false
      }
     ]
    },
    "price": {
     "cacheRead": 1.25,
     "input": 2.5,
     "output": 10.0
    },
    "provider": "openai",
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-4o-mini": {
    "date": "2026-12-27",
    "modes": {
     "fast": [
      {
       "factor": 1.6667,
       "long": false
      }
     ]
    },
    "price": {
     "cacheRead": 0.075,
     "input": 0.15,
     "output": 0.6
    },
    "provider": "openai",
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-5": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 0.125,
     "input": 1.25,
     "output": 10.0
    },
    "provider": "openai",
    "status": "Shut down",
    "url": "https://developers.openai.com/api/docs/models/gpt-5"
   },
   "gpt-5-chat-latest": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 0.125,
     "input": 1.25,
     "output": 10.0
    },
    "provider": "openai",
    "status": "Shut down",
    "url": "https://developers.openai.com/api/docs/models/gpt-5-chat-latest"
   },
   "gpt-5-codex": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 0.125,
     "input": 1.25,
     "output": 10.0
    },
    "provider": "openai",
    "status": "Shut down",
    "url": "https://developers.openai.com/api/docs/models/gpt-5-codex"
   },
   "gpt-5-mini": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 0.025,
     "input": 0.25,
     "output": 2.0
    },
    "provider": "openai",
    "status": "Shut down",
    "url": "https://developers.openai.com/api/docs/models/gpt-5-mini"
   },
   "gpt-5-nano": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 0.005,
     "input": 0.05,
     "output": 0.4
    },
    "provider": "openai",
    "status": "Shut down",
    "url": "https://developers.openai.com/api/docs/models/gpt-5-nano"
   },
   "gpt-5-pro": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": null,
     "input": 15.0,
     "output": 120.0
    },
    "provider": "openai",
    "status": "Shut down",
    "url": "https://developers.openai.com/api/docs/models/gpt-5-pro"
   },
   "gpt-5-search-api": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 0.125,
     "input": 1.25,
     "output": 10.0
    },
    "provider": "openai",
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-5.1": {
    "date": "2026-12-27",
    "modes": {
     "fast": [
      {
       "factor": 2.0,
       "long": false
      }
     ],
     "flex": [
      {
       "factor": 0.5,
       "long": false
      }
     ]
    },
    "price": {
     "cacheRead": 0.125,
     "input": 1.25,
     "output": 10.0
    },
    "provider": "openai",
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-5.1-chat-latest": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 0.125,
     "input": 1.25,
     "output": 10.0
    },
    "provider": "openai",
    "status": "Shut down",
    "url": "https://developers.openai.com/api/docs/models/gpt-5.1-chat-latest"
   },
   "gpt-5.1-codex": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 0.125,
     "input": 1.25,
     "output": 10.0
    },
    "provider": "openai",
    "status": "Shut down",
    "url": "https://developers.openai.com/api/docs/models/gpt-5.1-codex"
   },
   "gpt-5.1-codex-max": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 0.125,
     "input": 1.25,
     "output": 10.0
    },
    "provider": "openai",
    "status": "Shut down",
    "url": "https://developers.openai.com/api/docs/models/gpt-5.1-codex-max"
   },
   "gpt-5.1-codex-mini": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 0.025,
     "input": 0.25,
     "output": 2.0
    },
    "provider": "openai",
    "status": "Shut down",
    "url": "https://developers.openai.com/api/docs/models/gpt-5.1-codex-mini"
   },
   "gpt-5.2": {
    "date": "2026-12-27",
    "modes": {
     "fast": [
      {
       "factor": 2.0,
       "long": false
      }
     ],
     "flex": [
      {
       "factor": 0.5,
       "long": false
      }
     ]
    },
    "price": {
     "cacheRead": 0.175,
     "input": 1.75,
     "output": 14.0
    },
    "provider": "openai",
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-5.2-chat-latest": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 0.175,
     "input": 1.75,
     "output": 14.0
    },
    "provider": "openai",
    "status": "Shut down",
    "url": "https://developers.openai.com/api/docs/models/gpt-5.2-chat-latest"
   },
   "gpt-5.2-codex": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 0.175,
     "input": 1.75,
     "output": 14.0
    },
    "provider": "openai",
    "status": "Shut down",
    "url": "https://developers.openai.com/api/docs/models/gpt-5.2-codex"
   },
   "gpt-5.2-pro": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": null,
     "input": 21.0,
     "output": 168.0
    },
    "provider": "openai",
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-5.3-chat-latest": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 0.175,
     "input": 1.75,
     "output": 14.0
    },
    "provider": "openai",
    "status": "Shut down",
    "url": "https://developers.openai.com/api/docs/models/gpt-5.3-chat-latest"
   },
   "gpt-5.3-codex": {
    "date": "2026-12-27",
    "modes": {
     "fast": [
      {
       "factor": 2.0,
       "long": false
      }
     ]
    },
    "price": {
     "cacheRead": 0.175,
     "input": 1.75,
     "output": 14.0
    },
    "provider": "openai",
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-5.4": {
    "date": "2026-12-27",
    "long": {
     "cacheRead": 0.5,
     "cacheWrite1h": null,
     "cacheWrite5m": null,
     "input": 5.0,
     "output": 22.5
    },
    "modes": {
     "fast": [
      {
       "factor": 2.0,
       "long": false
      }
     ],
     "flex": [
      {
       "factor": 0.5,
       "long": true
      }
     ]
    },
    "price": {
     "cacheRead": 0.25,
     "cacheWrite1h": null,
     "cacheWrite5m": null,
     "input": 2.5,
     "output": 15.0
    },
    "provider": "openai",
    "threshold": 272000,
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-5.4-mini": {
    "date": "2026-12-27",
    "modes": {
     "fast": [
      {
       "factor": 2.0,
       "long": false
      }
     ],
     "flex": [
      {
       "factor": 0.5,
       "long": false
      }
     ]
    },
    "price": {
     "cacheRead": 0.075,
     "input": 0.75,
     "output": 4.5
    },
    "provider": "openai",
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-5.4-nano": {
    "date": "2026-12-27",
    "modes": {
     "flex": [
      {
       "factor": 0.5,
       "long": false
      }
     ]
    },
    "price": {
     "cacheRead": 0.02,
     "input": 0.2,
     "output": 1.25
    },
    "provider": "openai",
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-5.4-pro": {
    "date": "2026-12-27",
    "long": {
     "cacheRead": null,
     "cacheWrite1h": null,
     "cacheWrite5m": null,
     "input": 60.0,
     "output": 270.0
    },
    "modes": {
     "flex": [
      {
       "factor": 0.5,
       "long": true
      }
     ]
    },
    "price": {
     "cacheRead": null,
     "cacheWrite1h": null,
     "cacheWrite5m": null,
     "input": 30.0,
     "output": 180.0
    },
    "provider": "openai",
    "threshold": 272000,
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-5.5": {
    "date": "2026-12-27",
    "long": {
     "cacheRead": 1.0,
     "cacheWrite1h": null,
     "cacheWrite5m": null,
     "input": 10.0,
     "output": 45.0
    },
    "modes": {
     "fast": [
      {
       "factor": 2.5,
       "long": false
      }
     ],
     "flex": [
      {
       "factor": 0.5,
       "long": true
      }
     ]
    },
    "price": {
     "cacheRead": 0.5,
     "cacheWrite1h": null,
     "cacheWrite5m": null,
     "input": 5.0,
     "output": 30.0
    },
    "provider": "openai",
    "threshold": 272000,
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-5.5-cyber-preview": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 1.25,
     "input": 12.5,
     "output": 75.0
    },
    "provider": "openai",
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-5.5-pro": {
    "date": "2026-12-27",
    "long": {
     "cacheRead": null,
     "cacheWrite1h": null,
     "cacheWrite5m": null,
     "input": 60.0,
     "output": 270.0
    },
    "modes": {
     "flex": [
      {
       "factor": 0.5,
       "long": false
      }
     ]
    },
    "price": {
     "cacheRead": null,
     "cacheWrite1h": null,
     "cacheWrite5m": null,
     "input": 30.0,
     "output": 180.0
    },
    "provider": "openai",
    "threshold": 272000,
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-5.6": {
    "aliasOf": "gpt-5.6-sol",
    "date": "2026-12-27",
    "long": {
     "cacheRead": 1.0,
     "cacheWrite1h": 25.0,
     "cacheWrite5m": 12.5,
     "input": 10.0,
     "output": 45.0
    },
    "modes": {
     "fast": [
      {
       "factor": 2.0,
       "long": true
      }
     ],
     "flex": [
      {
       "factor": 0.5,
       "long": true
      }
     ]
    },
    "price": {
     "cacheRead": 0.5,
     "cacheWrite1h": 12.5,
     "cacheWrite5m": 6.25,
     "input": 5.0,
     "output": 30.0
    },
    "provider": "openai",
    "threshold": 272000,
    "url": "https://developers.openai.com/api/docs/models/gpt-5.6"
   },
   "gpt-5.6-cyber": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 1.25,
     "cacheWrite1h": 31.25,
     "cacheWrite5m": 15.625,
     "input": 12.5,
     "output": 75.0
    },
    "provider": "openai",
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-5.6-luna": {
    "date": "2026-12-27",
    "long": {
     "cacheRead": 0.04,
     "cacheWrite1h": 1.0,
     "cacheWrite5m": 0.5,
     "input": 0.4,
     "output": 1.8
    },
    "modes": {
     "fast": [
      {
       "factor": 2.0,
       "long": true
      }
     ],
     "flex": [
      {
       "factor": 0.5,
       "long": true
      }
     ]
    },
    "price": {
     "cacheRead": 0.02,
     "cacheWrite1h": 0.5,
     "cacheWrite5m": 0.25,
     "input": 0.2,
     "output": 1.2
    },
    "provider": "openai",
    "threshold": 272000,
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-5.6-sol": {
    "date": "2026-12-27",
    "long": {
     "cacheRead": 1.0,
     "cacheWrite1h": 25.0,
     "cacheWrite5m": 12.5,
     "input": 10.0,
     "output": 45.0
    },
    "modes": {
     "fast": [
      {
       "factor": 2.0,
       "long": true
      }
     ],
     "flex": [
      {
       "factor": 0.5,
       "long": true
      }
     ]
    },
    "price": {
     "cacheRead": 0.5,
     "cacheWrite1h": 12.5,
     "cacheWrite5m": 6.25,
     "input": 5.0,
     "output": 30.0
    },
    "provider": "openai",
    "threshold": 272000,
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-5.6-terra": {
    "date": "2026-12-27",
    "long": {
     "cacheRead": 0.4,
     "cacheWrite1h": 10.0,
     "cacheWrite5m": 5.0,
     "input": 4.0,
     "output": 18.0
    },
    "modes": {
     "fast": [
      {
       "factor": 2.0,
       "long": true
      }
     ],
     "flex": [
      {
       "factor": 0.5,
       "long": true
      }
     ]
    },
    "price": {
     "cacheRead": 0.2,
     "cacheWrite1h": 5.0,
     "cacheWrite5m": 2.5,
     "input": 2.0,
     "output": 12.0
    },
    "provider": "openai",
    "threshold": 272000,
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-6-astra": {
    "date": "2026-12-27",
    "long": {
     "cacheRead": 2.0,
     "cacheWrite1h": 50.0,
     "cacheWrite5m": 25.0,
     "input": 20.0,
     "output": 75.0
    },
    "modes": {
     "fast": [
      {
       "factor": 2.0,
       "long": true
      }
     ],
     "flex": [
      {
       "factor": 0.5,
       "long": true
      }
     ],
     "ultrafast": [
      {
       "factor": 6.0,
       "long": true
      }
     ]
    },
    "price": {
     "cacheRead": 1.0,
     "cacheWrite1h": 25.0,
     "cacheWrite5m": 12.5,
     "input": 10.0,
     "output": 50.0
    },
    "provider": "openai",
    "threshold": 272000,
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-6-astra-healthcare": {
    "date": "2026-12-27",
    "long": {
     "cacheRead": 2.0,
     "input": 20.0,
     "output": 75.0
    },
    "modes": {
     "fast": [
      {
       "factor": 2.0,
       "long": true
      }
     ]
    },
    "price": {
     "cacheRead": 1.0,
     "input": 10.0,
     "output": 50.0
    },
    "provider": "openai",
    "threshold": 272000,
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-6-astra-law": {
    "date": "2026-12-27",
    "long": {
     "cacheRead": 2.0,
     "input": 20.0,
     "output": 75.0
    },
    "price": {
     "cacheRead": 1.0,
     "input": 10.0,
     "output": 50.0
    },
    "provider": "openai",
    "threshold": 272000,
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-6-cyber": {
    "date": "2026-12-27",
    "long": {
     "cacheRead": 4.0,
     "cacheWrite1h": 100.0,
     "cacheWrite5m": 50.0,
     "input": 40.0,
     "output": 150.0
    },
    "price": {
     "cacheRead": 2.0,
     "cacheWrite1h": 50.0,
     "cacheWrite5m": 25.0,
     "input": 20.0,
     "output": 100.0
    },
    "provider": "openai",
    "threshold": 272000,
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-6-luna": {
    "date": "2026-12-27",
    "long": {
     "cacheRead": 0.02,
     "cacheWrite1h": 0.5,
     "cacheWrite5m": 0.25,
     "input": 0.2,
     "output": 0.75
    },
    "modes": {
     "fast": [
      {
       "factor": 2.0,
       "long": true
      }
     ],
     "flex": [
      {
       "factor": 0.5,
       "long": true
      }
     ]
    },
    "price": {
     "cacheRead": 0.01,
     "cacheWrite1h": 0.25,
     "cacheWrite5m": 0.125,
     "input": 0.1,
     "output": 0.5
    },
    "provider": "openai",
    "threshold": 272000,
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-6-luna-healthcare": {
    "date": "2026-12-27",
    "long": {
     "cacheRead": 0.02,
     "cacheWrite1h": 0.5,
     "cacheWrite5m": 0.25,
     "input": 0.2,
     "output": 0.75
    },
    "modes": {
     "fast": [
      {
       "factor": 2.0,
       "long": true
      }
     ]
    },
    "price": {
     "cacheRead": 0.01,
     "cacheWrite1h": 0.25,
     "cacheWrite5m": 0.125,
     "input": 0.1,
     "output": 0.5
    },
    "provider": "openai",
    "threshold": 272000,
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-6-rosalind": {
    "date": "2026-12-27",
    "long": {
     "cacheRead": 2.0,
     "cacheWrite1h": 50.0,
     "cacheWrite5m": 25.0,
     "input": 20.0,
     "output": 75.0
    },
    "price": {
     "cacheRead": 1.0,
     "cacheWrite1h": 25.0,
     "cacheWrite5m": 12.5,
     "input": 10.0,
     "output": 50.0
    },
    "provider": "openai",
    "threshold": 272000,
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-6-sol": {
    "date": "2026-12-27",
    "long": {
     "cacheRead": 0.4,
     "cacheWrite1h": 10.0,
     "cacheWrite5m": 5.0,
     "input": 4.0,
     "output": 15.0
    },
    "modes": {
     "fast": [
      {
       "factor": 2.0,
       "long": true
      }
     ],
     "flex": [
      {
       "factor": 0.5,
       "long": true
      }
     ]
    },
    "price": {
     "cacheRead": 0.2,
     "cacheWrite1h": 5.0,
     "cacheWrite5m": 2.5,
     "input": 2.0,
     "output": 10.0
    },
    "provider": "openai",
    "threshold": 272000,
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-6.1-sol": {
    "date": "2026-12-27",
    "long": {
     "cacheRead": 0.2,
     "cacheWrite1h": 10.0,
     "cacheWrite5m": 5.0,
     "input": 4.0,
     "output": 15.0
    },
    "modes": {
     "fast": [
      {
       "factor": 2.0,
       "long": true
      }
     ],
     "flex": [
      {
       "factor": 0.5,
       "long": true
      }
     ],
     "ultrafast": [
      {
       "factor": 6.0,
       "long": true
      }
     ]
    },
    "price": {
     "cacheRead": 0.1,
     "cacheWrite1h": 5.0,
     "cacheWrite5m": 2.5,
     "input": 2.0,
     "output": 10.0
    },
    "provider": "openai",
    "threshold": 272000,
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-6.1-sol-healthcare": {
    "date": "2026-12-27",
    "long": {
     "cacheRead": 0.2,
     "input": 4.0,
     "output": 15.0
    },
    "modes": {
     "fast": [
      {
       "factor": 2.0,
       "long": true
      }
     ]
    },
    "price": {
     "cacheRead": 0.1,
     "input": 2.0,
     "output": 10.0
    },
    "provider": "openai",
    "threshold": 272000,
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-6.1-terra": {
    "date": "2026-12-27",
    "long": {
     "cacheRead": 0.1,
     "cacheWrite1h": 5.0,
     "cacheWrite5m": 2.5,
     "input": 2.0,
     "output": 7.5
    },
    "modes": {
     "fast": [
      {
       "factor": 2.0,
       "long": true
      }
     ],
     "flex": [
      {
       "factor": 0.5,
       "long": true
      }
     ]
    },
    "price": {
     "cacheRead": 0.05,
     "cacheWrite1h": 2.5,
     "cacheWrite5m": 1.25,
     "input": 1.0,
     "output": 5.0
    },
    "provider": "openai",
    "threshold": 272000,
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-6.1-terra-healthcare": {
    "date": "2026-12-27",
    "long": {
     "cacheRead": 0.1,
     "cacheWrite1h": 5.0,
     "cacheWrite5m": 2.5,
     "input": 2.0,
     "output": 7.5
    },
    "modes": {
     "fast": [
      {
       "factor": 2.0,
       "long": true
      }
     ]
    },
    "price": {
     "cacheRead": 0.05,
     "cacheWrite1h": 2.5,
     "cacheWrite5m": 1.25,
     "input": 1.0,
     "output": 5.0
    },
    "provider": "openai",
    "threshold": 272000,
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-6.2-astra": {
    "date": "2026-12-27",
    "long": {
     "cacheRead": 0.8,
     "cacheWrite1h": 40.0,
     "cacheWrite5m": 20.0,
     "input": 16.0,
     "output": 60.0
    },
    "modes": {
     "fast": [
      {
       "factor": 2.0,
       "long": true
      }
     ],
     "ultrafast": [
      {
       "factor": 3.0,
       "long": true
      },
      {
       "factor": 6.0,
       "long": true,
       "since": "2027-03-01T08:00:00Z"
      }
     ]
    },
    "price": {
     "cacheRead": 0.4,
     "cacheWrite1h": 20.0,
     "cacheWrite5m": 10.0,
     "input": 8.0,
     "output": 40.0
    },
    "provider": "openai",
    "threshold": 272000,
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-6.2-astra-healthcare": {
    "date": "2026-12-27",
    "long": {
     "cacheRead": 0.8,
     "cacheWrite1h": 40.0,
     "cacheWrite5m": 20.0,
     "input": 16.0,
     "output": 60.0
    },
    "modes": {
     "fast": [
      {
       "factor": 2.0,
       "long": true
      }
     ]
    },
    "price": {
     "cacheRead": 0.4,
     "cacheWrite1h": 20.0,
     "cacheWrite5m": 10.0,
     "input": 8.0,
     "output": 40.0
    },
    "provider": "openai",
    "threshold": 272000,
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-6.2-astra-law": {
    "date": "2026-12-27",
    "long": {
     "cacheRead": 0.8,
     "cacheWrite1h": 40.0,
     "cacheWrite5m": 20.0,
     "input": 16.0,
     "output": 60.0
    },
    "price": {
     "cacheRead": 0.4,
     "cacheWrite1h": 20.0,
     "cacheWrite5m": 10.0,
     "input": 8.0,
     "output": 40.0
    },
    "provider": "openai",
    "threshold": 272000,
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-6.2-cyber": {
    "date": "2026-12-27",
    "long": {
     "cacheRead": 4.0,
     "cacheWrite1h": 200.0,
     "cacheWrite5m": 100.0,
     "input": 80.0,
     "output": 300.0
    },
    "price": {
     "cacheRead": 2.0,
     "cacheWrite1h": 100.0,
     "cacheWrite5m": 50.0,
     "input": 40.0,
     "output": 200.0
    },
    "provider": "openai",
    "threshold": 272000,
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-6.2-sol": {
    "date": "2026-12-27",
    "long": {
     "cacheRead": 0.2,
     "cacheWrite1h": 10.0,
     "cacheWrite5m": 5.0,
     "input": 4.0,
     "output": 15.0
    },
    "modes": {
     "fast": [
      {
       "factor": 2.0,
       "long": true
      }
     ],
     "ultrafast": [
      {
       "factor": 3.0,
       "long": true
      },
      {
       "factor": 6.0,
       "long": true,
       "since": "2027-03-01T08:00:00Z"
      }
     ]
    },
    "price": {
     "cacheRead": 0.1,
     "cacheWrite1h": 5.0,
     "cacheWrite5m": 2.5,
     "input": 2.0,
     "output": 10.0
    },
    "provider": "openai",
    "threshold": 272000,
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-6.2-sol-healthcare": {
    "date": "2026-12-27",
    "long": {
     "cacheRead": 0.2,
     "cacheWrite1h": 10.0,
     "cacheWrite5m": 5.0,
     "input": 4.0,
     "output": 15.0
    },
    "modes": {
     "fast": [
      {
       "factor": 2.0,
       "long": true
      }
     ]
    },
    "price": {
     "cacheRead": 0.1,
     "cacheWrite1h": 5.0,
     "cacheWrite5m": 2.5,
     "input": 2.0,
     "output": 10.0
    },
    "provider": "openai",
    "threshold": 272000,
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-6.3-astra": {
    "date": "2026-12-27",
    "long": {
     "cacheRead": 0.8,
     "cacheWrite1h": 40.0,
     "cacheWrite5m": 20.0,
     "input": 16.0,
     "output": 60.0
    },
    "modes": {
     "fast": [
      {
       "factor": 2.0,
       "long": true
      }
     ]
    },
    "price": {
     "cacheRead": 0.4,
     "cacheWrite1h": 20.0,
     "cacheWrite5m": 10.0,
     "input": 8.0,
     "output": 40.0
    },
    "provider": "openai",
    "threshold": 272000,
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-6.3-astra-healthcare": {
    "date": "2026-12-27",
    "long": {
     "cacheRead": 0.8,
     "cacheWrite1h": 40.0,
     "cacheWrite5m": 20.0,
     "input": 16.0,
     "output": 60.0
    },
    "modes": {
     "fast": [
      {
       "factor": 2.0,
       "long": true
      }
     ]
    },
    "price": {
     "cacheRead": 0.4,
     "cacheWrite1h": 20.0,
     "cacheWrite5m": 10.0,
     "input": 8.0,
     "output": 40.0
    },
    "provider": "openai",
    "threshold": 272000,
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-6.3-astra-law": {
    "date": "2026-12-27",
    "long": {
     "cacheRead": 0.8,
     "cacheWrite1h": 40.0,
     "cacheWrite5m": 20.0,
     "input": 16.0,
     "output": 60.0
    },
    "price": {
     "cacheRead": 0.4,
     "cacheWrite1h": 20.0,
     "cacheWrite5m": 10.0,
     "input": 8.0,
     "output": 40.0
    },
    "provider": "openai",
    "threshold": 272000,
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-rosalind-discovery": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 0.5,
     "input": 5.0,
     "output": 25.0
    },
    "provider": "openai",
    "url": "https://developers.openai.com/api/docs/pricing"
   },
   "gpt-rosalind-research": {
    "date": "2026-12-27",
    "price": {
     "cacheRead": 0.5,
     "input": 5.0,
     "output": 25.0
    },
    "provider": "openai",
    "url": "https://developers.openai.com/api/docs/pricing"
   }
  },
  "notConfirmed": [
   "gpt-5-chat",
   "gpt-5.5-cyber",
   "gpt-daybreak-blue-latest",
   "gpt-daybreak-red-latest"
  ],
  "regionOpenAI": {
   "date": "2026-12-27",
   "factor": 1.1,
   "releasedOnOrAfter": "2026-03-05",
   "url": "https://developers.openai.com/api/docs/pricing"
  },
  "sources": [
   "https://platform.claude.com/docs/en/about-claude/pricing",
   "https://developers.openai.com/api/docs/pricing"
  ],
  "webSearch": {
   "anthropic": {
    "date": "2026-12-27",
    "price": 0.01,
    "url": "https://platform.claude.com/docs/en/about-claude/pricing"
   },
   "openai": {
    "date": "2026-12-27",
    "price": 0.01,
    "url": "https://developers.openai.com/api/docs/pricing"
   }
  }
 }
}
"""#
}
