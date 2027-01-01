# Copyright (c) 2026 Josafá de Pinho Souza. All rights reserved.
from __future__ import annotations

import json
from dataclasses import dataclass
from datetime import datetime, timezone
from enum import Enum
from pathlib import Path
from typing import Protocol, Sequence

from mega_virada import (
    AntiCollisionFilter,
    CompositeGameFilter,
    DeltaSystemFilter,
    GameGroupConfig,
    GeneratedGroup,
    MaxOverlapPortfolioRule,
    MegaSenaGame,
    Mod10Filter,
    RowOccupationFilter,
)


class PrizeTier(Enum):
    SENA = "Sena (6 acertos)"
    QUINA = "Quina (5 acertos)"
    QUADRA = "Quadra (4 acertos)"
    NONE = "Sem premiação"

    @classmethod
    def from_hit_count(cls, hits: int) -> PrizeTier:
        if not (0 <= hits <= 6):
            raise ValueError("A quantidade de acertos deve estar entre 0 e 6.")
        if hits == 6:
            return cls.SENA
        if hits == 5:
            return cls.QUINA
        if hits == 4:
            return cls.QUADRA
        return cls.NONE


@dataclass(frozen=True)
class GameCheckResult:
    group_name: str
    game: MegaSenaGame
    matched_numbers: tuple[int, ...]
    prize_tier: PrizeTier

    def __post_init__(self) -> None:
        if not self.group_name.strip():
            raise ValueError("O nome do grupo não pode ser vazio.")
        if len(self.matched_numbers) > 6:
            raise ValueError("Um jogo não pode ter mais de 6 acertos.")

    @property
    def hit_count(self) -> int:
        return len(self.matched_numbers)

    @property
    def is_winner(self) -> bool:
        return self.prize_tier is not PrizeTier.NONE


@dataclass(frozen=True)
class PortfolioCheckReport:
    official_draw: MegaSenaGame
    results: tuple[GameCheckResult, ...]

    def __post_init__(self) -> None:
        if not self.results:
            raise ValueError("O relatório precisa conter ao menos um jogo conferido.")

    @property
    def total_games(self) -> int:
        return len(self.results)

    @property
    def sena_count(self) -> int:
        return sum(1 for r in self.results if r.prize_tier is PrizeTier.SENA)

    @property
    def quina_count(self) -> int:
        return sum(1 for r in self.results if r.prize_tier is PrizeTier.QUINA)

    @property
    def quadra_count(self) -> int:
        return sum(1 for r in self.results if r.prize_tier is PrizeTier.QUADRA)

    @property
    def winning_results(self) -> tuple[GameCheckResult, ...]:
        return tuple(r for r in self.results if r.is_winner)


class PortfolioRepository(Protocol):
    def save(self, groups: Sequence[GeneratedGroup]) -> None: ...
    def load(self) -> list[GeneratedGroup]: ...


class CheckMegaViradaResultsUseCase:
    def __init__(self, repository: PortfolioRepository) -> None:
        self._repository = repository

    def execute(self, official_draw: MegaSenaGame) -> PortfolioCheckReport:
        groups = self._repository.load()
        if not groups:
            raise ValueError("Nenhum grupo de jogos encontrado no repositório.")

        official_set = frozenset(official_draw.numbers)
        results: list[GameCheckResult] = []

        for group in groups:
            for game in group.games:
                matched = tuple(sorted(n for n in game.numbers if n in official_set))
                tier = PrizeTier.from_hit_count(len(matched))
                results.append(
                    GameCheckResult(
                        group_name=group.name,
                        game=game,
                        matched_numbers=matched,
                        prize_tier=tier,
                    )
                )

        if not results:
            raise ValueError("Os grupos carregados não possuem jogos cadastrados.")

        return PortfolioCheckReport(
            official_draw=official_draw,
            results=tuple(results),
        )


class JsonPortfolioRepository:
    def __init__(self, file_path: Path) -> None:
        if file_path.suffix.lower() != ".json":
            raise ValueError("O arquivo de persistência deve ter extensão '.json'.")
        self._file_path = file_path

    def save(self, groups: Sequence[GeneratedGroup]) -> None:
        if not groups:
            raise ValueError("Não é possível salvar um portfólio vazio.")

        payload = {
            "generated_at_utc": datetime.now(timezone.utc).isoformat(),
            "total_games": sum(len(group.games) for group in groups),
            "groups": [
                {
                    "name": group.name,
                    "games": [list(game.numbers) for game in group.games],
                }
                for group in groups
            ],
        }

        self._file_path.parent.mkdir(parents=True, exist_ok=True)
        with self._file_path.open(mode="w", encoding="utf-8") as file:
            json.dump(payload, file, indent=2, ensure_ascii=False)

    def load(self) -> list[GeneratedGroup]:
        if not self._file_path.exists():
            raise FileNotFoundError(
                f"Arquivo de jogos não encontrado: {self._file_path}"
            )
        if not self._file_path.is_file():
            raise ValueError(f"O caminho informado não é um arquivo: {self._file_path}")

        with self._file_path.open(mode="r", encoding="utf-8") as file:
            raw_data = json.load(file)

        raw_groups = raw_data.get("groups")
        if not isinstance(raw_groups, list) or not raw_groups:
            raise ValueError("Estrutura JSON inválida: chave 'groups' ausente ou vazia.")

        loaded_groups: list[GeneratedGroup] = []
        for entry in raw_groups:
            name = entry.get("name", "")
            raw_games = entry.get("games", [])

            if not isinstance(name, str) or not name.strip():
                raise ValueError("Grupo sem nome válido no arquivo JSON.")
            if not isinstance(raw_games, list) or not raw_games:
                raise ValueError(f"Grupo '{name}' sem jogos válidos no arquivo JSON.")

            games = tuple(MegaSenaGame(tuple(numbers)) for numbers in raw_games)
            loaded_groups.append(GeneratedGroup(name=name, games=games))

        return loaded_groups


def build_default_configs() -> list[GameGroupConfig]:
    popular_numbers = (10, 33, 5, 53)
    return [
        GameGroupConfig(
            name="Grupo 1: Anti-Colisão (Teoria dos Jogos)",
            quantity=4,
            game_filter=AntiCollisionFilter(
                min_above_31=4,
                forbidden_numbers=popular_numbers,
                min_odds=2,
                max_odds=4,
            ),
            portfolio_rule=MaxOverlapPortfolioRule(max_overlap=0),
        ),
        GameGroupConfig(
            name="Grupo 2: Sistema de Deltas",
            quantity=4,
            game_filter=DeltaSystemFilter(
                min_mean_delta=9.0,
                max_mean_delta=9.8,
                min_delta=2,
                max_delta=15,
            ),
            portfolio_rule=MaxOverlapPortfolioRule(max_overlap=0),
        ),
        GameGroupConfig(
            name="Grupo 3: Módulo 10 + Geometria + Hamming Máximo",
            quantity=4,
            game_filter=CompositeGameFilter(
                filters=[
                    Mod10Filter(min_unique_endings=6),
                    RowOccupationFilter(min_rows=5, max_rows=5),
                ]
            ),
            portfolio_rule=MaxOverlapPortfolioRule(max_overlap=0),
        ),
    ]

