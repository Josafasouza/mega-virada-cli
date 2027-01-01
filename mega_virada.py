# Copyright (c) 2026 Josafá de Pinho Souza. All rights reserved.
from __future__ import annotations

import random
from dataclasses import dataclass
from typing import Protocol, Sequence


MEGA_MIN_NUMBER = 1
MEGA_MAX_NUMBER = 60
MEGA_GAME_SIZE = 6


@dataclass(frozen=True)
class MegaSenaGame:
    """Representa um volante válido de 6 dezenas da Mega-Sena."""

    numbers: tuple[int, ...]

    def __post_init__(self) -> None:
        if len(self.numbers) != MEGA_GAME_SIZE:
            raise ValueError(
                f"Um jogo da Mega-Sena deve conter exatamente {MEGA_GAME_SIZE} dezenas."
            )
        if len(set(self.numbers)) != MEGA_GAME_SIZE:
            raise ValueError("As dezenas de um jogo não podem se repetir.")
        if any(
            not (MEGA_MIN_NUMBER <= n <= MEGA_MAX_NUMBER)
            for n in self.numbers
        ):
            raise ValueError(
                f"Todas as dezenas devem estar entre "
                f"{MEGA_MIN_NUMBER} e {MEGA_MAX_NUMBER}."
            )
        object.__setattr__(self, "numbers", tuple(sorted(self.numbers)))

    @property
    def total_sum(self) -> int:
        return sum(self.numbers)

    @property
    def odd_count(self) -> int:
        return sum(1 for n in self.numbers if n % 2 != 0)

    @property
    def above_31_count(self) -> int:
        return sum(1 for n in self.numbers if n > 31)

    @property
    def deltas(self) -> tuple[int, ...]:
        return tuple(
            self.numbers[i + 1] - self.numbers[i]
            for i in range(MEGA_GAME_SIZE - 1)
        )

    @property
    def mean_delta(self) -> float:
        return sum(self.deltas) / len(self.deltas)

    @property
    def unique_last_digits(self) -> int:
        return len({n % 10 for n in self.numbers})

    @property
    def occupied_rows(self) -> int:
        return len({(n - 1) // 10 for n in self.numbers})

    def overlap_with(self, other: MegaSenaGame) -> int:
        return len(set(self.numbers).intersection(other.numbers))


class GameFilter(Protocol):
    def is_valid(self, game: MegaSenaGame) -> bool: ...


class PortfolioRule(Protocol):
    def is_compatible(
        self,
        candidate: MegaSenaGame,
        existing_games: Sequence[MegaSenaGame],
    ) -> bool: ...


class AntiCollisionFilter:
    def __init__(
        self,
        min_above_31: int = 4,
        forbidden_numbers: Sequence[int] = (),
        min_odds: int = 2,
        max_odds: int = 4,
    ) -> None:
        if not (0 <= min_above_31 <= MEGA_GAME_SIZE):
            raise ValueError("min_above_31 deve estar entre 0 e 6.")
        if min_odds < 0 or max_odds > MEGA_GAME_SIZE or min_odds > max_odds:
            raise ValueError("Intervalo de ímpares inválido.")

        self._min_above_31 = min_above_31
        self._forbidden = frozenset(forbidden_numbers)
        self._min_odds = min_odds
        self._max_odds = max_odds

    def is_valid(self, game: MegaSenaGame) -> bool:
        if game.above_31_count < self._min_above_31:
            return False
        if not (self._min_odds <= game.odd_count <= self._max_odds):
            return False
        if any(n in self._forbidden for n in game.numbers):
            return False
        return True


class DeltaSystemFilter:
    def __init__(
        self,
        min_mean_delta: float = 9.0,
        max_mean_delta: float = 9.8,
        min_delta: int = 2,
        max_delta: int = 15,
    ) -> None:
        if min_mean_delta <= 0 or min_mean_delta > max_mean_delta:
            raise ValueError("Intervalo de média de deltas inválido.")
        if min_delta < 1 or min_delta > max_delta:
            raise ValueError("Intervalo de deltas individuais inválido.")

        self._min_mean_delta = min_mean_delta
        self._max_mean_delta = max_mean_delta
        self._min_delta = min_delta
        self._max_delta = max_delta

    def is_valid(self, game: MegaSenaGame) -> bool:
        if not (self._min_mean_delta <= game.mean_delta <= self._max_mean_delta):
            return False
        return all(self._min_delta <= d <= self._max_delta for d in game.deltas)


class Mod10Filter:
    def __init__(self, min_unique_endings: int = 6) -> None:
        if not (1 <= min_unique_endings <= MEGA_GAME_SIZE):
            raise ValueError("min_unique_endings deve estar entre 1 e 6.")
        self._min_unique_endings = min_unique_endings

    def is_valid(self, game: MegaSenaGame) -> bool:
        return game.unique_last_digits >= self._min_unique_endings


class RowOccupationFilter:
    def __init__(self, min_rows: int = 5, max_rows: int = 5) -> None:
        if min_rows < 1 or max_rows > 6 or min_rows > max_rows:
            raise ValueError("Intervalo de linhas ocupadas inválido (1 a 6).")
        self._min_rows = min_rows
        self._max_rows = max_rows

    def is_valid(self, game: MegaSenaGame) -> bool:
        return self._min_rows <= game.occupied_rows <= self._max_rows


class CompositeGameFilter:
    def __init__(self, filters: Sequence[GameFilter]) -> None:
        if not filters:
            raise ValueError("Forneça ao menos um filtro para composição.")
        self._filters = tuple(filters)

    def is_valid(self, game: MegaSenaGame) -> bool:
        return all(game_filter.is_valid(game) for game_filter in self._filters)


class MaxOverlapPortfolioRule:
    def __init__(self, max_overlap: int = 0) -> None:
        if not (0 <= max_overlap < MEGA_GAME_SIZE):
            raise ValueError("max_overlap deve estar entre 0 e 5.")
        self._max_overlap = max_overlap

    def is_compatible(
        self,
        candidate: MegaSenaGame,
        existing_games: Sequence[MegaSenaGame],
    ) -> bool:
        return all(
            candidate.overlap_with(existing) <= self._max_overlap
            for existing in existing_games
        )


@dataclass(frozen=True)
class GameGroupConfig:
    name: str
    quantity: int
    game_filter: GameFilter
    portfolio_rule: PortfolioRule

    def __post_init__(self) -> None:
        if not self.name.strip():
            raise ValueError("O nome do grupo não pode ser vazio.")
        if self.quantity <= 0:
            raise ValueError("A quantidade de jogos do grupo deve ser positiva.")


@dataclass(frozen=True)
class GeneratedGroup:
    name: str
    games: tuple[MegaSenaGame, ...]


class GameGenerator(Protocol):
    def generate_candidate(self) -> MegaSenaGame: ...


class GenerateMegaViradaPortfolioUseCase:
    def __init__(self, generator: GameGenerator) -> None:
        self._generator = generator

    def execute(
        self,
        group_configs: Sequence[GameGroupConfig],
        max_attempts_per_group: int = 200_000,
    ) -> list[GeneratedGroup]:
        if not group_configs:
            raise ValueError("Forneça ao menos uma configuração de grupo.")
        if max_attempts_per_group <= 0:
            raise ValueError("max_attempts_per_group deve ser positivo.")

        return [
            self._generate_group(config, max_attempts_per_group)
            for config in group_configs
        ]

    def _generate_group(
        self,
        config: GameGroupConfig,
        max_attempts: int,
    ) -> GeneratedGroup:
        selected: list[MegaSenaGame] = []
        attempts = 0

        while len(selected) < config.quantity and attempts < max_attempts:
            attempts += 1
            candidate = self._generator.generate_candidate()

            if not config.game_filter.is_valid(candidate):
                continue
            if not config.portfolio_rule.is_compatible(candidate, selected):
                continue

            selected.append(candidate)

        if len(selected) < config.quantity:
            raise RuntimeError(
                f"Grupo '{config.name}': limite de {max_attempts} tentativas atingido "
                f"({len(selected)}/{config.quantity} jogos gerados)."
            )

        ordered = tuple(sorted(selected, key=lambda g: g.numbers))
        return GeneratedGroup(name=config.name, games=ordered)


class RandomMegaSenaGenerator:
    def __init__(self, seed: int | None = None) -> None:
        self._rng = random.Random(seed)
        self._pool = range(MEGA_MIN_NUMBER, MEGA_MAX_NUMBER + 1)

    def generate_candidate(self) -> MegaSenaGame:
        sampled = self._rng.sample(self._pool, MEGA_GAME_SIZE)
        return MegaSenaGame(tuple(sampled))

