---
license: apache-2.0
base_model: Qwen/Qwen2.5-1.5B-Instruct
language:
- de
- en
tags:
- gguf
- german
- language-learning
- lora
---

# Sprichst German tutor (Qwen2.5 1.5B, Q4_K_M)

The on-device tutor model of [Sprichst](https://sprichst.app), a German learning app.
It is [Qwen2.5-1.5B-Instruct](https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct) with a
LoRA fine-tune merged in, quantised to Q4_K_M GGUF for llama.cpp.

It is trained for three tasks, each answered as JSON in the format the app requests:

- **Correction**: fix only real mistakes in a learner's German sentence (articles,
  verb endings, spelling, capitalisation, word order) and leave correct sentences alone,
  with a short English explanation and a follow-up question.
- **Tutor chat**: correct the learner's message, reply briefly in simple German, and ask
  one new follow-up question.
- **Translation** between German and English.

## Training

- QLoRA (r=16, alpha=16, all linear layers), 2 epochs, learning only the answers.
- About 5,300 examples built from the Sprichst course content: course sentences left
  untouched or given one injected mistake with a known fix, course sentence pairs for
  translation, and hand-written tutor conversations.

## Results on the held-out test set

Test sentences never appear in training. Same settings as the app: JSON schema output,
temperature 0.2.

| | Qwen2.5 1.5B Instruct | This model |
|---|---|---|
| Correct sentences changed by mistake (lower is better) | 52.0% | 1.3% |
| Mistakes fixed exactly | 50.3% | 83.0% |
| Translation chrF | 67.9 | 74.0 |

## Limits

A 1.5B model still makes mistakes, especially with rarer words and spelling.
It is a practice aid, not an authority on German grammar.

## License

Apache 2.0, as the base model (Copyright Alibaba Cloud, Qwen team).
