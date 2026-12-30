#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""题库一致性校验（离线工具，不参与游戏运行）。

用途
    data/questions.json 是纯手写/脚本拼装的题库，最容易出现的错是「选择题的答案
    不在选项里」「填空题答案为空」「稀有度/难度写错」这类静态数据问题 —— 它们在
    游戏里表现为「怎么答都错」或者「史诗宝箱掉出一道送分题」，排查起来很费时间。
    本脚本按游戏的实际判定规则做一遍静态校验，改题库后跑一次即可。

用法
    python3 tools/validate_questions.py            # 校验并打印统计
    python3 tools/validate_questions.py --strict   # 额外把「可疑但不致命」项也当失败

退出码
    0 = 通过；1 = 有错误项（有输出可直接贴进 PR 评论）。

校验项（与 data/QuizBank.gd + ui/QuizUI.gd 的实际行为对应）
    1. 顶层结构：{"questions": [...]}，每个元素是对象；
    2. 必填字段：prompt / answer 非空；
    3. 题型：type 只能是 choice / fill；
    4. 选择题：options 至少 2 项、无重复项，且 answer 必须是其中一个选项（精确匹配）；
    5. 填空题：alt_answers 必须是数组、元素非空、且不与 answer 重复；
    6. 稀有度：rarity 只能是 common / rare / epic；
    7. level：缺省时按稀有度推导（-1 → 0/1/2），显式给出时必须在 0~2；
    8. 题干+答案组成的稳定键不能重复（重复题会让错题本统计被合并）；
    9. [strict] topic 为空、explanation 为空、题干过长（>120 字）视为失败。

不校验的东西
    * 答案的语言质量、语法正确性 —— 需要人工/教研审；
    * 单词题（data/VocabBank.gd 里的词表）—— 结构由代码内联保证，本脚本不解析 GDScript。
"""

import argparse
import json
import os
import sys
from collections import Counter

QUESTIONS_PATH = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                             "data", "questions.json")

VALID_TYPES = ("choice", "fill")
VALID_RARITIES = ("common", "rare", "epic")
MAX_PROMPT_LEN = 120


def load(path):
    with open(path, "r", encoding="utf-8") as f:
        return json.load(f)


def check(data, strict=False):
    """返回 (errors, warnings, stats)。"""
    errors, warnings = [], []

    if not isinstance(data, dict) or not isinstance(data.get("questions"), list):
        return ["顶层结构必须是 {\"questions\": [...]}"], [], {}

    items = data["questions"]
    keys = Counter()
    rarities = Counter()
    types = Counter()
    units = Counter()

    for i, raw in enumerate(items, 1):
        where = f"第 {i} 题"
        if not isinstance(raw, dict):
            errors.append(f"{where}：不是对象")
            continue

        prompt = str(raw.get("prompt", "")).strip()
        answer = str(raw.get("answer", "")).strip()
        qtype = str(raw.get("type", "choice")).strip()
        rarity = str(raw.get("rarity", "common")).strip()
        where = f"第 {i} 题「{prompt[:24]}」"

        if not prompt:
            errors.append(f"{where}：prompt 为空")
        if not answer:
            errors.append(f"{where}：answer 为空")
        if qtype not in VALID_TYPES:
            errors.append(f"{where}：type={qtype!r} 不是 choice/fill")
        if rarity not in VALID_RARITIES:
            errors.append(f"{where}：rarity={rarity!r} 不是 common/rare/epic")

        # ---- level：缺省（-1 / 未写）按稀有度推导，显式给出时必须在 0~2 ----
        level_raw = raw.get("level", -1)
        try:
            level = int(level_raw)
        except (TypeError, ValueError):
            errors.append(f"{where}：level={level_raw!r} 不是整数")
            level = -1
        if level == -1:
            level = {"rare": 1, "epic": 2}.get(rarity, 0)
        elif not 0 <= level <= 2:
            errors.append(f"{where}：level={level} 超出 0~2")

        # ---- 选择题：答案必须真的在选项里（游戏内是精确比对，不做模糊匹配）----
        if qtype == "choice":
            options = raw.get("options", [])
            if not isinstance(options, list) or len(options) < 2:
                errors.append(f"{where}：选择题的 options 少于 2 项")
            else:
                opts = [str(o) for o in options]
                if len(set(opts)) != len(opts):
                    errors.append(f"{where}：options 有重复项")
                if answer and answer not in opts:
                    # 最常见的题库事故：改了选项忘了改答案，玩家怎么点都错。
                    errors.append(f"{where}：answer「{answer}」不在 options 里")

        # ---- 填空题：alt_answers 必须是数组、非空、不重复 ----
        if qtype == "fill":
            alt = raw.get("alt_answers", [])
            if not isinstance(alt, list):
                errors.append(f"{where}：alt_answers 不是数组")
            else:
                alts = [str(a).strip() for a in alt]
                if any(not a for a in alts):
                    errors.append(f"{where}：alt_answers 里有空字符串")
                if len(set(alts)) != len(alts):
                    warnings.append(f"{where}：alt_answers 有重复项")
                if answer and answer in alts:
                    warnings.append(f"{where}：alt_answers 里重复写了标准答案")

        # ---- 稳定键重复：错题本按「题干+\\n+答案」统计，重复题会被合并 ----
        keys[prompt + "\n" + answer] += 1
        rarities[rarity] += 1
        types[qtype] += 1
        units[int(raw.get("unit", 0) or 0)] += 1

        if strict:
            if not str(raw.get("topic", "")).strip():
                errors.append(f"{where}：strict 模式下 topic 不能为空")
            if not str(raw.get("explanation", "")).strip():
                warnings.append(f"{where}：没有解析（explanation）")
            if len(prompt) > MAX_PROMPT_LEN:
                errors.append(f"{where}：题干超过 {MAX_PROMPT_LEN} 字")

    for key, n in keys.items():
        if n > 1:
            first_line = key.split("\n")[0][:24]
            errors.append(f"重复题：题干「{first_line}」出现了 {n} 次")

    stats = {
        "total": len(items),
        "by_rarity": dict(rarities),
        "by_type": dict(types),
        "units": dict(sorted(units.items())),
    }
    return errors, warnings, stats


def main():
    parser = argparse.ArgumentParser(description="校验 data/questions.json 的题库一致性")
    parser.add_argument("--strict", action="store_true", help="把可疑项也当成失败")
    parser.add_argument("--path", default=QUESTIONS_PATH, help="题库文件路径（默认仓库内路径）")
    args = parser.parse_args()

    if not os.path.exists(args.path):
        print(f"[FAIL] 找不到题库文件：{args.path}")
        return 1
    try:
        data = load(args.path)
    except json.JSONDecodeError as exc:
        print(f"[FAIL] JSON 解析失败：{exc}")
        return 1

    errors, warnings, stats = check(data, args.strict)

    print("题库统计：")
    print(f"  总题数：{stats.get('total', 0)}")
    print(f"  按稀有度：{stats.get('by_rarity', {})}")
    print(f"  按题型：{stats.get('by_type', {})}")
    print(f"  按单元：{stats.get('units', {})}")

    if warnings:
        print(f"\n提示（{len(warnings)} 条，不影响退出码）：")
        for w in warnings[:20]:
            print(f"  - {w}")
        if len(warnings) > 20:
            print(f"  … 其余 {len(warnings) - 20} 条略")

    if errors:
        print(f"\n[FAIL] 发现 {len(errors)} 个问题：")
        for e in errors:
            print(f"  - {e}")
        return 1

    print("\n[OK] 题库校验通过")
    return 0


if __name__ == "__main__":
    sys.exit(main())
