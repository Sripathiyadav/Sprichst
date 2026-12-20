"""Write the Kaggle training notebooks: sprichst_qwen_lora.ipynb, sprichst_gemma_lora.ipynb, sprichst_qwen35_lora.ipynb and sprichst_gemma4_lora.ipynb.

Kept as code so the notebooks are reviewable in Git. Run:
    python3 finetune/make_notebook.py
"""
import json
from pathlib import Path

QWEN = {
    "title": "Qwen2.5 1.5B Instruct", "out": "sprichst-qwen2.5-1.5b", "file": "sprichst_qwen_lora.ipynb",
    "load": """from unsloth import FastLanguageModel as Loader
import torch

MAX_LEN = 2048
model, tokenizer = Loader.from_pretrained(
    model_name='unsloth/Qwen2.5-1.5B-Instruct',
    max_seq_length=MAX_LEN,
    load_in_4bit=True,  # QLoRA: frozen base in 4-bit, small trainable adapter
)
model = Loader.get_peft_model(
    model,
    r=16,
    lora_alpha=16,
    lora_dropout=0,
    target_modules=['q_proj', 'k_proj', 'v_proj', 'o_proj', 'gate_proj', 'up_proj', 'down_proj'],
    use_gradient_checkpointing='unsloth',
    random_state=7,
)""",
    "to_text": "tokenizer.apply_chat_template(m, tokenize=False)",
    "user": "<|im_start|>user\\n", "model": "<|im_start|>assistant\\n",
    "batch": (4, 4),
}
GEMMA = {
    "title": "Gemma 3 4B IT", "out": "sprichst-gemma-3-4b", "file": "sprichst_gemma_lora.ipynb",
    "load": """from unsloth import FastModel as Loader
from unsloth.chat_templates import get_chat_template
import torch

MAX_LEN = 2048
model, tokenizer = Loader.from_pretrained(
    model_name='unsloth/gemma-3-4b-it',
    max_seq_length=MAX_LEN,
    load_in_4bit=True,  # QLoRA: frozen base in 4-bit, small trainable adapter
)
model = Loader.get_peft_model(
    model,
    finetune_vision_layers=False,  # text only
    finetune_language_layers=True,
    finetune_attention_modules=True,
    finetune_mlp_modules=True,
    r=16,
    lora_alpha=16,
    lora_dropout=0,
    random_state=7,
)
tokenizer = get_chat_template(tokenizer, 'gemma-3')""",
    # The trainer adds <bos> itself; a second one from the template hurts training.
    "to_text": "tokenizer.apply_chat_template(m, tokenize=False).removeprefix('<bos>')",
    "user": "<start_of_turn>user\\n", "model": "<start_of_turn>model\\n",
    "batch": (2, 8),  # 262k-word vocabulary: smaller batches fit the T4
}


QWEN35 = {
    "title": "Qwen3.5 4B", "out": "sprichst-qwen3.5-4b", "file": "sprichst_qwen35_lora.ipynb",
    "load": """from unsloth import FastLanguageModel as Loader
import torch

MAX_LEN = 2048
model, tokenizer = Loader.from_pretrained(
    model_name='unsloth/Qwen3.5-4B',
    max_seq_length=MAX_LEN,
    load_in_4bit=False,  # Unsloth: 4-bit QLoRA hurts Qwen3.5; 16-bit LoRA fits the T4
    load_in_16bit=True,
)
model = Loader.get_peft_model(
    model,
    r=16,
    lora_alpha=16,
    lora_dropout=0,
    target_modules=['q_proj', 'k_proj', 'v_proj', 'o_proj', 'gate_proj', 'up_proj', 'down_proj'],
    use_gradient_checkpointing='unsloth',
    random_state=7,
)""",
    # Train exactly what the app sends: thinking off, so the answer follows an empty <think> block.
    "to_text": "tokenizer.apply_chat_template(m[:-1], tokenize=False, add_generation_prompt=True, enable_thinking=False) + m[-1]['content'] + '<|im_end|>\\n'",
    "user": "<|im_start|>user\\n", "model": "<|im_start|>assistant\\n<think>\\n\\n</think>\\n\\n",
    "batch": (2, 8),
}


GEMMA4 = {
    "title": "Gemma 4 E4B IT", "out": "sprichst-gemma-4-e4b", "file": "sprichst_gemma4_lora.ipynb",
    "load": """from unsloth import FastModel as Loader
import torch

MAX_LEN = 2048
model, tokenizer = Loader.from_pretrained(
    model_name='unsloth/gemma-4-E4B-it',
    max_seq_length=MAX_LEN,
    load_in_4bit=True,  # QLoRA: frozen base in 4-bit, small trainable adapter
)
model = Loader.get_peft_model(
    model,
    finetune_vision_layers=False,  # text only
    finetune_language_layers=True,
    finetune_attention_modules=True,
    finetune_mlp_modules=True,
    r=16,
    lora_alpha=16,
    lora_dropout=0,
    random_state=7,
)""",
    # The model's own template (thinking off, as the app sends it); the trainer adds <bos> itself.
    "to_text": "tokenizer.apply_chat_template(m, tokenize=False).removeprefix('<bos>')",
    "user": "<|turn>user\\n", "model": "<|turn>model\\n",
    "batch": (2, 8),
    # v8 trained gentler (1 epoch, 1e-4) and scored the same as v7 (2 epochs,
    # 2e-4) with more repeated questions, so v9 is back on v7's settings.
    "epochs": 2, "lr": "2e-4",
    # v10: one merged file at the strength v9 scored best with (0.5), plus the
    # adapter as a GGUF LoRA to test other strengths.
    "base": "unsloth/gemma-4-E4B-it", "scale": 0.5,
}


# Phone-sized: one merged ~3 GB file. The adapter is merged at SCALE (E4B scored best at 0.5),
# and also exported as a GGUF LoRA so other strengths can be tested with --lora-scaled.
GEMMA4_E2B = dict(GEMMA4, title="Gemma 4 E2B IT", out="sprichst-gemma-4-e2b",
                  file="sprichst_gemma4_e2b_lora.ipynb", base="unsloth/gemma-4-E2B-it", scale=0.5,
                  load=GEMMA4["load"].replace("gemma-4-E4B-it", "gemma-4-E2B-it"))
GEMMA4_E2B["base"] = "unsloth/gemma-4-E2B-it"


def cells(m):
    return [
("md", f"""# Sprichst tutor: LoRA fine-tune of {m['title']}

Runs on a free Kaggle GPU (T4). Needs: **Accelerator: GPU T4**, **Internet: on**, and the
`sprichst-tutor-data` dataset added as input (train*.jsonl and valid.jsonl from `finetune/build_dataset.py`).

Output (in `/kaggle/working`): the LoRA adapter, and a Q4_K_M GGUF in `{m['out']}_gguf/`
ready for the app."""),
("code", """%%capture
!rm -rf /kaggle/working/*  # a draft session keeps the last run's outputs; the export needs the disk
!pip install -q unsloth"""),
("code", """import os; os.environ['CUDA_VISIBLE_DEVICES'] = '0'  # one GPU for Unsloth
import glob, json, os
from datasets import load_dataset

data_dir = os.path.dirname(glob.glob('/kaggle/input/**/valid.jsonl', recursive=True)[0])
print('data from', data_dir)
ds = load_dataset('json', data_files={
    'train': sorted(glob.glob(f'{data_dir}/train*.jsonl')),  # split in parts: Kaggle's 10 MB upload limit
    'valid': f'{data_dir}/valid.jsonl',
})
print(ds)"""),
("code", m["load"]),
("code", f"""def to_text(batch):
    return {{'text': [{m['to_text']} for m in batch['messages']]}}

ds = ds.map(to_text, batched=True, remove_columns=ds['train'].column_names)
print(ds['train'][0]['text'][-400:])"""),
("code", f"""from trl import SFTTrainer, SFTConfig
from unsloth.chat_templates import train_on_responses_only

trainer = SFTTrainer(
    model=model,
    tokenizer=tokenizer,
    train_dataset=ds['train'],
    eval_dataset=ds['valid'],
    args=SFTConfig(
        dataset_text_field='text',
        per_device_train_batch_size={m['batch'][0]},
        gradient_accumulation_steps={m['batch'][1]},
        num_train_epochs={m.get('epochs', 2)},
        learning_rate={m.get('lr', '2e-4')},
        lr_scheduler_type='cosine',
        warmup_ratio=0.03,
        weight_decay=0.01,
        logging_steps=10,
        eval_strategy='steps',
        eval_steps=100,
        save_strategy='steps',
        save_steps=100,
        save_total_limit=2,
        fp16=not torch.cuda.is_bf16_supported(),
        bf16=torch.cuda.is_bf16_supported(),
        optim='adamw_8bit',
        seed=7,
        output_dir='/kaggle/working/checkpoints',
        report_to='none',
    ),
)
# Learn only the answers, not the (long, fixed) prompts.
trainer = train_on_responses_only(
    trainer,
    instruction_part='{m['user']}',
    response_part='{m['model']}',
)
stats = trainer.train()
print(stats)"""),
("code", """# Quick look: three validation prompts (not trained on). Never blocks the export below.
try:
    Loader.for_inference(model)
    for row in [json.loads(l) for l in open(f'{data_dir}/valid.jsonl')][:3]:
        prompt = tokenizer.apply_chat_template(row['messages'][:2], tokenize=False, add_generation_prompt=True)
        ids = tokenizer(text=[prompt], return_tensors='pt', add_special_tokens=False).to('cuda')
        out = model.generate(**ids, max_new_tokens=200, temperature=0.2, do_sample=True)
        print('MODEL:', tokenizer.batch_decode(out[:, ids['input_ids'].shape[1]:], skip_special_tokens=True)[0])
        print('WANT:', row['messages'][2]['content'], '\\n')
except Exception as e:
    print('sample skipped:', e)"""),
("code", f"""import shutil
model.save_pretrained('/kaggle/working/sprichst-lora')
tokenizer.save_pretrained('/kaggle/working/sprichst-lora')
shutil.rmtree('/kaggle/working/checkpoints', ignore_errors=True)
{scale_src(m)}# Merge the adapter and export the GGUF the app loads. The 16-bit merge and f16 GGUF need
# ~32 GB for a 4B+ model, more than /kaggle/working's 20 GB, so build in /tmp and copy back.
model.save_pretrained_gguf('/tmp/{m['out']}', tokenizer, quantization_method='q4_k_m')"""),
("code", f"""# Keep only what we download: the Q4_K_M GGUF and the adapter.
import glob
fs = glob.glob('/tmp/{m['out']}*/**/*.gguf', recursive=True)
q4 = [f for f in fs if 'q4_k_m' in f.lower()][0]
os.makedirs('/kaggle/working/{m['out']}', exist_ok=True)
shutil.copy(q4, '/kaggle/working/{m['out']}/' + os.path.basename(q4))
for f in glob.glob('/kaggle/working/**/*.gguf', recursive=True):
    print(f, round(os.path.getsize(f) / 1e6), 'MB')"""),
]


def scale_src(m):
    if "scale" not in m:
        return ""
    return f"""# Merge at partial strength: halving lora_B halves the adapter's change to every weight.
import torch
with torch.no_grad():
    for n, p in model.named_parameters():
        if 'lora_B' in n:
            p.mul_({m['scale']})
"""


def adapter_gguf(m):
    return ("code", f"""# The adapter as a GGUF LoRA too (full strength), to try other strengths with --lora-scaled.
!git clone -q --depth 1 https://github.com/ggml-org/llama.cpp /tmp/llama.cpp
!pip install -q gguf
from huggingface_hub import snapshot_download
base = snapshot_download('{m['base']}', allow_patterns=['*.json'])
!python /tmp/llama.cpp/convert_lora_to_gguf.py /kaggle/working/sprichst-lora --base {{base}} --outtype f16 --outfile /kaggle/working/{m['out']}-lora.gguf
!ls -la /kaggle/working /kaggle/working/{m['out']}""")


def cell(kind, src):
    lines = src.splitlines(keepends=True)
    if kind == "md":
        return {"cell_type": "markdown", "metadata": {}, "source": lines}
    return {"cell_type": "code", "metadata": {}, "execution_count": None, "outputs": [], "source": lines}


for m in (QWEN, GEMMA, QWEN35, GEMMA4, GEMMA4_E2B):
    nb = {
        "cells": [cell(k, src) for k, src in cells(m) + ([adapter_gguf(m)] if "scale" in m else [])],
        "metadata": {
            "kernelspec": {"display_name": "Python 3", "language": "python", "name": "python3"},
            "language_info": {"name": "python"},
            "kaggle": {"accelerator": "gpu", "isInternetEnabled": True},
        },
        "nbformat": 4,
        "nbformat_minor": 5,
    }
    out = Path(__file__).with_name(m["file"])
    out.write_text(json.dumps(nb, indent=1))
    print("wrote", out)
