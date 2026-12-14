"""Bundle Android's bilingual questionnaire and offline cards without a second copy."""
import ast
import json
import re
import xml.etree.ElementTree as ET
from pathlib import Path

MAIN = Path(__file__).resolve().parents[1] / "android/app/src/main"
APP = MAIN / "java/com/plantdiseases/app"


def strings(folder):
    root = ET.parse(MAIN / "res" / folder / "strings.xml")
    return {
        item.attrib["name"]: "".join(item.itertext()).replace("\\'", "'")
        for item in root.findall("string")
        if item.attrib["name"].startswith("symptom_")
    }


def questionnaire():
    src = (APP / "ui/symptom/SymptomCheckerActivity.kt").read_text(encoding="utf-8")
    questions = []
    for chunk in src.split("Question(")[1:]:
        match = re.match(r'\s*"(\w+)",\s*R.string.(symptom_q_\w+),', chunk)
        if not match:
            continue
        options = re.findall(r'Option\("(\w+)",\s*R\.string\.(\w+)\)', chunk)
        questions.append(dict(id=match[1], label=match[2], options=[
            dict(id=k, label=v) for k, v in options
        ]))
    translations = [strings("values"), strings("values-ru")]
    if len(questions) != 5 or sum(len(q["options"]) for q in questions) != 29:
        raise ValueError("Review Android symptom questions and API contract")
    for lang in translations:
        for question in questions:
            for item in [question] + question["options"]:
                if not lang[item["label"]]:
                    raise ValueError(item["label"])
    return questions, translations


def literal(node):
    # Only the strings, integers, concatenations and lists in the Kotlin tables.
    if isinstance(node, ast.Constant) and type(node.value) in (str, int):
        return node.value
    if isinstance(node, ast.BinOp) and isinstance(node.op, ast.Add):
        return literal(node.left) + literal(node.right)
    if isinstance(node, ast.Call) and getattr(node.func, "id", "") == "listOf":
        return [literal(arg) for arg in node.args]
    raise ValueError("Unsupported Android care table expression")


def cards():
    src = (APP / "util/OfflineScanContent.kt").read_text(encoding="utf-8")
    cards, rules = {}, {}
    for key, kind, args in re.findall(
        r'"(\w+)" to (CareCard|CareRules)\((.*?)\n        \),', src, re.S
    ):
        call = ast.parse(f"{kind}({args})", mode="eval").body
        if kind == "CareCard":
            cards[key] = {kw.arg: literal(kw.value) for kw in call.keywords}
        else:
            days, light, low, high, en, ru, follow = map(literal, call.args)
            rules[key] = dict(days=days, light=light, humidity=f"{low}-{high}%",
                              actionEn=en, actionRu=ru, follow=follow)
    if len(cards) != 8 or cards.keys() != rules.keys():
        raise ValueError("Review Android care table format")
    for key, card in cards.items():
        for name in ("description", "treatment", "prevention"):
            for lang in ("En", "Ru"):
                if not card[name + lang]:
                    raise ValueError(key)
        card.update(rules[key])
    return cards


if __name__ == "__main__":
    questions, labels = questionnaire()
    content = dict(questions=questions, labels=labels, cards=cards())
    print(json.dumps(content, ensure_ascii=False, indent=2))
