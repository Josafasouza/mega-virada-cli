# Copyright (c) 2026 Josafá de Pinho Souza. All rights reserved.
from __future__ import annotations

import json
from pathlib import Path

import pytest

from mega_virada import GeneratedGroup, MegaSenaGame
from mega_virada_exporter import CsvCheckReportExporter
from mega_virada_persistence import (
    CheckMegaViradaResultsUseCase,
    JsonPortfolioRepository,
    PrizeTier,
)


class InMemoryPortfolioRepository:
    def __init__(self, groups: list[GeneratedGroup]) -> None:
        self._groups = groups

    def save(self, groups: list[GeneratedGroup]) -> None:
        self._groups = list(groups)

    def load(self) -> list[GeneratedGroup]:
        return list(self._groups)


class TestJsonPortfolioRepository:
    def test_rejects_non_json_extension(self, tmp_path: Path) -> None:
        with pytest.raises(ValueError, match=".json"):
            JsonPortfolioRepository(file_path=tmp_path / "jogos.txt")

    def test_save_and_load_roundtrip(self, tmp_path: Path) -> None:
        json_file = tmp_path / "portfolio.json"
        repo = JsonPortfolioRepository(file_path=json_file)

        original = [
            GeneratedGroup(
                name="Grupo 1: Anti-Colisão",
                games=(
                    MegaSenaGame((7, 19, 34, 41, 48, 57)),
                    MegaSenaGame((4, 26, 37, 44, 52, 59)),
                ),
            )
        ]

        repo.save(original)
        loaded = repo.load()

        assert json_file.exists()
        assert loaded == original

    def test_save_rejects_empty_portfolio(self, tmp_path: Path) -> None:
        repo = JsonPortfolioRepository(file_path=tmp_path / "vazio.json")
        with pytest.raises(ValueError, match="vazio"):
            repo.save([])

    def test_load_raises_when_file_missing(self, tmp_path: Path) -> None:
        repo = JsonPortfolioRepository(file_path=tmp_path / "inexistente.json")
        with pytest.raises(FileNotFoundError):
            repo.load()

    def test_load_rejects_corrupted_json_structure(self, tmp_path: Path) -> None:
        json_file = tmp_path / "corrompido.json"
        json_file.write_text('{"invalid_key": []}', encoding="utf-8")

        repo = JsonPortfolioRepository(file_path=json_file)
        with pytest.raises(ValueError, match="groups"):
            repo.load()

    def test_load_enforces_domain_guard_clauses(self, tmp_path: Path) -> None:
        json_file = tmp_path / "dezena_invalida.json"
        payload = {
            "groups": [
                {
                    "name": "Grupo Adulterado",
                    "games": [[1, 2, 3, 4, 5, 99]],
                }
            ]
        }
        json_file.write_text(json.dumps(payload), encoding="utf-8")

        repo = JsonPortfolioRepository(file_path=json_file)
        with pytest.raises(ValueError, match="entre 1 e 60"):
            repo.load()


class TestCheckMegaViradaResultsUseCase:
    def test_identifies_sena_quina_quadra_and_none(self) -> None:
        official = MegaSenaGame((4, 15, 28, 37, 48, 59))

        groups = [
            GeneratedGroup(
                name="Grupo Teste",
                games=(
                    MegaSenaGame((4, 15, 28, 37, 48, 59)),
                    MegaSenaGame((4, 15, 28, 37, 48, 60)),
                    MegaSenaGame((4, 15, 28, 37, 50, 60)),
                    MegaSenaGame((1, 2, 3, 4, 15, 28)),
                ),
            )
        ]

        repo = InMemoryPortfolioRepository(groups=groups)
        use_case = CheckMegaViradaResultsUseCase(repository=repo)
        report = use_case.execute(official_draw=official)

        assert report.total_games == 4
        assert report.sena_count == 1
        assert report.quina_count == 1
        assert report.quadra_count == 1
        assert len(report.winning_results) == 3
        assert [r.prize_tier for r in report.results] == [
            PrizeTier.SENA,
            PrizeTier.QUINA,
            PrizeTier.QUADRA,
            PrizeTier.NONE,
        ]

    def test_raises_when_repository_is_empty(self) -> None:
        repo = InMemoryPortfolioRepository(groups=[])
        use_case = CheckMegaViradaResultsUseCase(repository=repo)

        with pytest.raises(ValueError, match="Nenhum grupo"):
            use_case.execute(official_draw=MegaSenaGame((1, 2, 3, 4, 5, 6)))


class TestCsvCheckReportExporter:
    def test_rejects_non_csv_extension(self, tmp_path: Path) -> None:
        with pytest.raises(ValueError, match=".csv"):
            CsvCheckReportExporter(output_path=tmp_path / "boletim.xlsx")

    def test_exports_valid_csv_with_summary(self, tmp_path: Path) -> None:
        official = MegaSenaGame((4, 15, 28, 37, 48, 59))
        groups = [
            GeneratedGroup(
                name="Grupo 1",
                games=(MegaSenaGame((4, 15, 28, 37, 50, 60)),),
            )
        ]
        report = CheckMegaViradaResultsUseCase(
            repository=InMemoryPortfolioRepository(groups)
        ).execute(official_draw=official)

        csv_path = tmp_path / "boletim.csv"
        exporter = CsvCheckReportExporter(output_path=csv_path)
        exported = exporter.export(report)

        content = exported.read_text(encoding="utf-8-sig")
        assert "Quadra (4 acertos)" in content
        assert "04 - 15 - 28 - 37" in content
        assert "Consolidado;0;0;1;1" in content

