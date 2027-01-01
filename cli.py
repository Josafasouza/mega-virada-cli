# Copyright (c) 2026 Josafá de Pinho Souza. All rights reserved.
from __future__ import annotations

import argparse
from pathlib import Path
from typing import Sequence

from mega_virada import (
    GenerateMegaViradaPortfolioUseCase,
    MegaSenaGame,
    RandomMegaSenaGenerator,
)
from mega_virada_covering import (
    GenerateCoveringGroupUseCase,
    OptimalC1064Solver,
)
from mega_virada_exporter import CsvCheckReportExporter
from mega_virada_persistence import (
    CheckMegaViradaResultsUseCase,
    JsonPortfolioRepository,
    build_default_configs,
)


def handle_generate(args: argparse.Namespace) -> None:
    repository = JsonPortfolioRepository(file_path=Path(args.arquivo))
    generator = RandomMegaSenaGenerator(seed=args.seed)
    use_case = GenerateMegaViradaPortfolioUseCase(generator=generator)

    portfolio = use_case.execute(group_configs=build_default_configs())

    if args.fechamento_10:
        covering_use_case = GenerateCoveringGroupUseCase(
            solver=OptimalC1064Solver(seed=args.seed or 2026)
        )
        covering_group = covering_use_case.execute(
            pool_numbers=args.fechamento_10,
            guarantee_hits=4,
        )
        portfolio.append(covering_group)

    repository.save(portfolio)

    total = sum(len(group.games) for group in portfolio)
    print(f"{total} jogos gerados e salvos em: {Path(args.arquivo).resolve()}")


def handle_check(args: argparse.Namespace) -> None:
    repository = JsonPortfolioRepository(file_path=Path(args.arquivo))
    official_draw = MegaSenaGame(tuple(args.dezenas))
    use_case = CheckMegaViradaResultsUseCase(repository=repository)

    report = use_case.execute(official_draw=official_draw)

    official_fmt = " - ".join(f"{n:02d}" for n in report.official_draw.numbers)
    print(f"\nResultado Oficial  : [{official_fmt}]")
    print(f"Bilhetes Conferidos: {report.total_games}")
    print("-" * 70)

    for idx, res in enumerate(report.results, start=1):
        game_fmt = " - ".join(f"{n:02d}" for n in res.game.numbers)
        hits_fmt = (
            ", ".join(f"{n:02d}" for n in res.matched_numbers)
            if res.matched_numbers
            else "nenhuma"
        )
        badge = f"*** {res.prize_tier.value} ***" if res.is_winner else res.prize_tier.value
        print(
            f"Jogo {idx:02d}: [{game_fmt}] | "
            f"Acertos: {res.hit_count} ({hits_fmt}) | {badge}"
        )

    print("-" * 70)
    print(
        f"Resumo -> Sena: {report.sena_count} | "
        f"Quina: {report.quina_count} | "
        f"Quadra: {report.quadra_count}"
    )

    if args.exportar_csv:
        exporter = CsvCheckReportExporter(output_path=Path(args.exportar_csv))
        saved_path = exporter.export(report)
        print(f"Boletim exportado em CSV/Excel: {saved_path.resolve()}")


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="mega-virada",
        description="Gerador e conferidor de portfólios da Mega da Virada.",
    )
    subparsers = parser.add_subparsers(dest="command", required=True)

    gen_parser = subparsers.add_parser(
        "gerar", help="Gera os jogos nos modelos configurados e salva em JSON."
    )
    gen_parser.add_argument(
        "--arquivo",
        default="jogos_mega_virada.json",
        help="Caminho do arquivo JSON de saída (padrão: jogos_mega_virada.json).",
    )
    gen_parser.add_argument(
        "--seed",
        type=int,
        default=None,
        help="Semente opcional para geração determinística.",
    )
    gen_parser.add_argument(
        "--fechamento-10",
        type=int,
        nargs=10,
        default=None,
        metavar="N",
        help="Opcional: 10 dezenas para o 4º grupo ótimo C(10, 6, 4) com 20 jogos.",
    )
    gen_parser.set_defaults(handler=handle_generate)

    check_parser = subparsers.add_parser(
        "conferir", help="Confere os jogos salvos contra as 6 dezenas oficiais."
    )
    check_parser.add_argument(
        "--dezenas",
        type=int,
        nargs=6,
        required=True,
        metavar=("D1", "D2", "D3", "D4", "D5", "D6"),
        help="As 6 dezenas sorteadas (ex: --dezenas 04 15 28 37 48 59).",
    )
    check_parser.add_argument(
        "--arquivo",
        default="jogos_mega_virada.json",
        help="Caminho do arquivo JSON com os jogos salvos.",
    )
    check_parser.add_argument(
        "--exportar-csv",
        default=None,
        help="Caminho opcional para exportar o boletim em CSV (ex: boletim.csv).",
    )
    check_parser.set_defaults(handler=handle_check)

    return parser


def main(argv: Sequence[str] | None = None) -> None:
    parser = build_parser()
    args = parser.parse_args(argv)
    args.handler(args)


if __name__ == "__main__":
    main()

