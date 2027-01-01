# Copyright (c) 2026 Josafá de Pinho Souza. All rights reserved.
from __future__ import annotations

import random
from dataclasses import dataclass
from typing import Protocol, Sequence

LOTOFACIL_MIN_NUMBER = 1
LOTOFACIL_MAX_NUMBER = 25
LOTOFACIL_GAME_SIZE = 15

# 16 dezenas da moldura do volante 5x5 da Lotofácil
LOTOFACIL_FRAME_NUMBERS: frozenset[int] = frozenset(
    {1, 2, 3, 4, 5, 6, 10, 11, 15, 16, 20, 21, 22, 23, 24, 25}
)


@dataclass(frozen=True)
class LotofacilGame:
    """Representa um volante válido de 15 dezenas da Lotofácil (1 a 25)."""

    numbers: tuple[int, ...]

    def __post_init__(self) -> None:
        if len(self.numbers) != LOTOFACIL_GAME_SIZE:
            raise ValueError(
                f"Um jogo da Lotofácil deve conter exatamente {LOTOFACIL_GAME_SIZE} dezenas."
            )
        if len(set(self.numbers)) != LOTOFACIL_GAME_SIZE:
            raise ValueError("As dezenas de um jogo não podem se repetir.")
        if any(
            not (LOTOFACIL_MIN_NUMBER <= n <= LOTOFACIL_MAX_NUMBER)
            for n in self.numbers
        ):
            raise ValueError(
                f"Todas as dezenas devem estar entre "
                f"{LOTOFACIL_MIN_NUMBER} e {LOTOFACIL_MAX_NUMBER}."
            )
        object.__setattr__(self, "numbers", tuple(sorted(self.numbers)))

    @property
    def total_sum(self) -> int:
        return sum(self.numbers)

    @property
    def odd_count(self) -> int:
        return sum(1 for n in self.numbers if n % 2 != 0)

    @property
    def frame_count(self) -> int:
        return sum(1 for n in self.numbers if n in LOTOFACIL_FRAME_NUMBERS)

    def repeated_from(self, reference: LotofacilGame) -> int:
        return len(set(self.numbers).intersection(reference.numbers))


class LotofacilFilter(Protocol):
    def is_valid(self, game: LotofacilGame) -> bool: ...


class FrameFilter:
    """Filtra quantidade de dezenas na moldura (padrão histórico: 9 a 11)."""

    def __init__(self, min_frame: int = 9, max_frame: int = 11) -> None:
        if min_frame < 0 or max_frame > LOTOFACIL_GAME_SIZE or min_frame > max_frame:
            raise ValueError("Intervalo de moldura inválido.")
        self._min_frame = min_frame
        self._max_frame = max_frame

    def is_valid(self, game: LotofacilGame) -> bool:
        return self._min_frame <= game.frame_count <= self._max_frame


class OddParityFilter:
    """Filtra quantidade de dezenas ímpares (padrão histórico: 7 a 9)."""

    def __init__(self, min_odds: int = 7, max_odds: int = 9) -> None:
        if min_odds < 0 or max_odds > LOTOFACIL_GAME_SIZE or min_odds > max_odds:
            raise ValueError("Intervalo de ímpares inválido.")
        self._min_odds = min_odds
        self._max_odds = max_odds

    def is_valid(self, game: LotofacilGame) -> bool:
        return self._min_odds <= game.odd_count <= self._max_odds


class SumRangeFilter:
    """Filtra a soma total das 15 dezenas (padrão histórico: 180 a 210)."""

    def __init__(self, min_sum: int = 180, max_sum: int = 210) -> None:
        if min_sum <= 0 or min_sum > max_sum:
            raise ValueError("Intervalo de soma inválido.")
        self._min_sum = min_sum
        self._max_sum = max_sum

    def is_valid(self, game: LotofacilGame) -> bool:
        return self._min_sum <= game.total_sum <= self._max_sum


class RepeatedFromLastDrawFilter:
    """Filtra dezenas repetidas em relação ao concurso anterior (padrão: 8 a 10)."""

    def __init__(
        self,
        last_draw: LotofacilGame,
        min_repeated: int = 8,
        max_repeated: int = 10,
    ) -> None:
        if min_repeated < 0 or max_repeated > LOTOFACIL_GAME_SIZE or min_repeated > max_repeated:
            raise ValueError("Intervalo de repetidas inválido.")
        self._last_draw = last_draw
        self._min_repeated = min_repeated
        self._max_repeated = max_repeated

    def is_valid(self, game: LotofacilGame) -> bool:
        rep = game.repeated_from(self._last_draw)
        return self._min_repeated <= rep <= self._max_repeated


class CompositeLotofacilFilter:
    """Compõe múltiplos filtros de Lotofácil (Composição sobre Herança)."""

    def __init__(self, filters: Sequence[LotofacilFilter]) -> None:
        if not filters:
            raise ValueError("Forneça ao menos um filtro para composição.")
        self._filters = tuple(filters)

    def is_valid(self, game: LotofacilGame) -> bool:
        return all(f.is_valid(game) for f in self._filters)


class LotofacilGenerator(Protocol):
    def generate_candidate(self) -> LotofacilGame: ...


class RandomLotofacilGenerator:
    def __init__(self, seed: int | None = None) -> None:
        self._rng = random.Random(seed)
        self._pool = range(LOTOFACIL_MIN_NUMBER, LOTOFACIL_MAX_NUMBER + 1)

    def generate_candidate(self) -> LotofacilGame:
        return LotofacilGame(tuple(self._rng.sample(self._pool, LOTOFACIL_GAME_SIZE)))


class GenerateLotofacilPortfolioUseCase:
    def __init__(self, generator: LotofacilGenerator) -> None:
        self._generator = generator

    def execute(
        self,
        quantity: int,
        game_filter: LotofacilFilter,
        max_attempts: int = 200_000,
    ) -> tuple[LotofacilGame, ...]:
        if quantity <= 0:
            raise ValueError("A quantidade de jogos deve ser maior que zero.")
        if max_attempts <= 0:
            raise ValueError("max_attempts deve ser maior que zero.")

        selected: list[LotofacilGame] = []
        seen: set[tuple[int, ...]] = set()
        attempts = 0

        while len(selected) < quantity and attempts < max_attempts:
            attempts += 1
            candidate = self._generator.generate_candidate()
            if candidate.numbers in seen:
                continue
            if not game_filter.is_valid(candidate):
                continue
            seen.add(candidate.numbers)
            selected.append(candidate)

        if len(selected) < quantity:
            raise RuntimeError(
                f"Limite de {max_attempts} tentativas atingido "
                f"({len(selected)}/{quantity} jogos gerados)."
            )

        return tuple(sorted(selected, key=lambda g: g.numbers))


def format_lotofacil_as_text(
    games: Sequence[LotofacilGame],
    last_draw: LotofacilGame | None = None,
) -> str:
    if not games:
        raise ValueError("Não é possível formatar uma lista vazia de jogos.")

    lines: list[str] = [
        "LOTOFÁCIL - PORTFÓLIO DE JOGOS FILTRADOS",
        "=" * 72,
    ]
    for idx, game in enumerate(games, start=1):
        dezenas = " - ".join(f"{n:02d}" for n in game.numbers)
        rep_str = (
            f" | Rep: {game.repeated_from(last_draw)}" if last_draw is not None else ""
        )
        lines.append(
            f"Jogo {idx:02d}: {dezenas}  |  "
            f"Mold: {game.frame_count} | Ímp: {game.odd_count} | "
            f"Soma: {game.total_sum}{rep_str}"
        )

    lines.append("=" * 72)
    lines.append(f"Total: {len(games)} jogos")
    return "\n".join(lines) + "\n"

