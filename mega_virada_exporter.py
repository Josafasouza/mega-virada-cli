# Copyright (c) 2026 Josafá de Pinho Souza. All rights reserved.
from __future__ import annotations

import csv
from pathlib import Path
from typing import Protocol, Sequence

from mega_virada import GeneratedGroup
from mega_virada_persistence import PortfolioCheckReport


def format_portfolio_as_text(groups: Sequence[GeneratedGroup]) -> str:
    if not groups:
        raise ValueError("Não é possível formatar um portfólio vazio.")

    lines: list[str] = [
        "MEGA DA VIRADA - PORTFÓLIO DE JOGOS",
        "=" * 60,
    ]
    covered: set[int] = set()
    index = 1

    for group in groups:
        lines.append(f"\n[{group.name}]")
        lines.append("-" * 60)
        for game in group.games:
            covered.update(game.numbers)
            dezenas = " - ".join(f"{n:02d}" for n in game.numbers)
            lines.append(
                f"Jogo {index:02d}: {dezenas}  |  "
                f">31: {game.above_31_count} | "
                f"Delta: {game.mean_delta:.1f} | "
                f"Mod10: {game.unique_last_digits} | "
                f"Soma: {game.total_sum}"
            )
            index += 1

    lines.append("\n" + "=" * 60)
    lines.append(f"Total: {index - 1} jogos | Cobertura: {len(covered)}/60 dezenas")
    return "\n".join(lines) + "\n"


def format_check_report_as_text(report: PortfolioCheckReport) -> str:
    official_fmt = " - ".join(f"{n:02d}" for n in report.official_draw.numbers)
    lines: list[str] = [
        "MEGA DA VIRADA - BOLETIM DE CONFERÊNCIA",
        "=" * 68,
        f"Resultado Oficial  : [{official_fmt}]",
        f"Bilhetes Conferidos: {report.total_games}",
        "-" * 68,
    ]

    for idx, res in enumerate(report.results, start=1):
        game_fmt = " - ".join(f"{n:02d}" for n in res.game.numbers)
        hits_fmt = (
            ", ".join(f"{n:02d}" for n in res.matched_numbers)
            if res.matched_numbers
            else "nenhuma"
        )
        badge = f"*** {res.prize_tier.value} ***" if res.is_winner else res.prize_tier.value
        lines.append(
            f"Jogo {idx:02d} ({res.group_name}): [{game_fmt}] | "
            f"Acertos: {res.hit_count} ({hits_fmt}) | {badge}"
        )

    lines.append("-" * 68)
    lines.append(
        f"Resumo -> Sena: {report.sena_count} | "
        f"Quina: {report.quina_count} | "
        f"Quadra: {report.quadra_count} | "
        f"Total: {report.total_games}"
    )
    return "\n".join(lines) + "\n"


class PortfolioExporter(Protocol):
    def export(self, groups: Sequence[GeneratedGroup]) -> Path: ...


class CheckReportExporter(Protocol):
    def export(self, report: PortfolioCheckReport) -> Path: ...


class TxtPortfolioExporter:
    def __init__(self, output_path: Path) -> None:
        if output_path.suffix.lower() != ".txt":
            raise ValueError("O arquivo de exportação deve ter extensão '.txt'.")
        self._output_path = output_path

    def export(self, groups: Sequence[GeneratedGroup]) -> Path:
        content = format_portfolio_as_text(groups)
        self._output_path.parent.mkdir(parents=True, exist_ok=True)
        self._output_path.write_text(content, encoding="utf-8")
        return self._output_path


class TxtCheckReportExporter:
    def __init__(self, output_path: Path) -> None:
        if output_path.suffix.lower() != ".txt":
            raise ValueError("O arquivo de exportação deve ter extensão '.txt'.")
        self._output_path = output_path

    def export(self, report: PortfolioCheckReport) -> Path:
        content = format_check_report_as_text(report)
        self._output_path.parent.mkdir(parents=True, exist_ok=True)
        self._output_path.write_text(content, encoding="utf-8")
        return self._output_path


class CsvCheckReportExporter:
    def __init__(self, output_path: Path, delimiter: str = ";") -> None:
        if output_path.suffix.lower() != ".csv":
            raise ValueError("O arquivo de exportação deve ter extensão '.csv'.")
        if len(delimiter) != 1:
            raise ValueError("O delimitador deve conter exatamente 1 caractere.")
        self._output_path = output_path
        self._delimiter = delimiter

    def export(self, report: PortfolioCheckReport) -> Path:
        self._output_path.parent.mkdir(parents=True, exist_ok=True)
        official_fmt = " - ".join(f"{n:02d}" for n in report.official_draw.numbers)

        with self._output_path.open(mode="w", encoding="utf-8-sig", newline="") as file:
            writer = csv.writer(file, delimiter=self._delimiter)
            writer.writerow([
                "Jogo", "Grupo", "Dezenas Jogadas", "Resultado Oficial",
                "Acertos", "Dezenas Acertadas", "Faixa de Premiação",
            ])
            for idx, res in enumerate(report.results, start=1):
                game_fmt = " - ".join(f"{n:02d}" for n in res.game.numbers)
                hits_fmt = (
                    " - ".join(f"{n:02d}" for n in res.matched_numbers)
                    if res.matched_numbers else "-"
                )
                writer.writerow([
                    f"Jogo {idx:02d}", res.group_name, game_fmt, official_fmt,
                    res.hit_count, hits_fmt, res.prize_tier.value,
                ])
            writer.writerow([])
            writer.writerow(["Resumo", "Sena", "Quina", "Quadra", "Total de Jogos"])
            writer.writerow([
                "Consolidado", report.sena_count, report.quina_count,
                report.quadra_count, report.total_games,
            ])

        return self._output_path
