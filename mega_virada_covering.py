# Copyright (c) 2026 Josafá de Pinho Souza. All rights reserved.
from __future__ import annotations

import random
from dataclasses import dataclass
from itertools import combinations
from typing import Protocol, Sequence

from mega_virada import (
    GeneratedGroup,
    MEGA_GAME_SIZE,
    MEGA_MAX_NUMBER,
    MEGA_MIN_NUMBER,
    MegaSenaGame,
)


@dataclass(frozen=True)
class CoveringDesignSpec:
    """Especificação de um fechamento matemático C(v, k, t)."""

    pool_numbers: tuple[int, ...]
    ticket_size: int = MEGA_GAME_SIZE
    guarantee_hits: int = 4

    def __post_init__(self) -> None:
        unique_numbers = tuple(sorted(set(self.pool_numbers)))
        if len(unique_numbers) != len(self.pool_numbers):
            raise ValueError("As dezenas base do fechamento não podem se repetir.")
        if any(not (MEGA_MIN_NUMBER <= n <= MEGA_MAX_NUMBER) for n in unique_numbers):
            raise ValueError(
                f"Todas as dezenas devem estar entre {MEGA_MIN_NUMBER} e {MEGA_MAX_NUMBER}."
            )
        if self.ticket_size != MEGA_GAME_SIZE:
            raise ValueError(f"O tamanho do volante deve ser {MEGA_GAME_SIZE}.")
        if not (2 <= self.guarantee_hits < self.ticket_size):
            raise ValueError("A garantia de acertos (t) deve estar entre 2 e 5.")
        if len(unique_numbers) <= self.ticket_size:
            raise ValueError(
                f"O fechamento exige mais de {self.ticket_size} dezenas base."
            )

        object.__setattr__(self, "pool_numbers", unique_numbers)


class CoveringDesignSolver(Protocol):
    def solve(self, spec: CoveringDesignSpec) -> tuple[MegaSenaGame, ...]: ...


class GreedyCoveringDesignSolver:
    """Resolve C(v, 6, t) via algoritmo guloso (Greedy Set Cover)."""

    def solve(self, spec: CoveringDesignSpec) -> tuple[MegaSenaGame, ...]:
        uncovered_targets: set[tuple[int, ...]] = set(
            combinations(spec.pool_numbers, spec.guarantee_hits)
        )
        candidate_blocks: list[tuple[tuple[int, ...], frozenset[tuple[int, ...]]]] = [
            (block, frozenset(combinations(block, spec.guarantee_hits)))
            for block in combinations(spec.pool_numbers, spec.ticket_size)
        ]

        selected_games: list[MegaSenaGame] = []

        while uncovered_targets:
            best_block, best_covered = max(
                candidate_blocks,
                key=lambda item: len(item[1].intersection(uncovered_targets)),
            )
            uncovered_targets.difference_update(best_covered)
            selected_games.append(MegaSenaGame(best_block))

        return tuple(sorted(selected_games, key=lambda g: g.numbers))


class OptimalC1064Solver:
    """
    Resolve C(10, 6, 4) no mínimo teórico exato de 20 jogos via Tabu Search
    com reinício automático, mantendo 100% de garantia matemática de Quadra.
    """

    OPTIMAL_BLOCK_COUNT = 20

    def __init__(
        self,
        seed: int = 2026,
        max_restarts: int = 20,
        iterations_per_restart: int = 2_000,
        tabu_tenure: int = 7,
    ) -> None:
        if max_restarts <= 0 or iterations_per_restart <= 0:
            raise ValueError("max_restarts e iterations_per_restart devem ser positivos.")
        if tabu_tenure < 0:
            raise ValueError("tabu_tenure não pode ser negativo.")

        self._seed = seed
        self._max_restarts = max_restarts
        self._iterations_per_restart = iterations_per_restart
        self._tabu_tenure = tabu_tenure

    def solve(self, spec: CoveringDesignSpec) -> tuple[MegaSenaGame, ...]:
        if len(spec.pool_numbers) != 10:
            raise ValueError("OptimalC1064Solver exige exatamente 10 dezenas no pool.")
        if spec.guarantee_hits != 4:
            raise ValueError("OptimalC1064Solver suporta apenas garantia de Quadra (t=4).")

        rng = random.Random(self._seed)

        targets = list(combinations(range(10), 4))
        target_to_idx = {target: idx for idx, target in enumerate(targets)}
        blocks = list(combinations(range(10), 6))

        block_targets: list[frozenset[int]] = [
            frozenset(target_to_idx[t] for t in combinations(block, 4))
            for block in blocks
        ]
        target_to_blocks: list[tuple[int, ...]] = [
            tuple(b_idx for b_idx, cov in enumerate(block_targets) if t_idx in cov)
            for t_idx in range(len(targets))
        ]

        for _ in range(self._max_restarts):
            selected = rng.sample(range(len(blocks)), self.OPTIMAL_BLOCK_COUNT)
            selected_set = set(selected)

            counts = [0] * len(targets)
            for b_idx in selected:
                for t_idx in block_targets[b_idx]:
                    counts[t_idx] += 1

            uncovered = {idx for idx, count in enumerate(counts) if count == 0}
            tabu_until: dict[int, int] = {}

            for step in range(1, self._iterations_per_restart + 1):
                if not uncovered:
                    pool = spec.pool_numbers
                    games = [
                        MegaSenaGame(tuple(pool[i] for i in blocks[b_idx]))
                        for b_idx in selected
                    ]
                    return tuple(sorted(games, key=lambda g: g.numbers))

                target_u = rng.choice(tuple(uncovered))
                candidates_add = [
                    b for b in target_to_blocks[target_u] if b not in selected_set
                ]

                best_delta = len(targets) + 1
                best_swaps: list[tuple[int, int]] = []

                for add_b in candidates_add:
                    add_cov = block_targets[add_b]
                    newly_covered = sum(1 for t in add_cov if counts[t] == 0)

                    for rem_b in selected:
                        rem_cov = block_targets[rem_b]
                        newly_uncovered = sum(
                            1 for t in rem_cov if counts[t] == 1 and t not in add_cov
                        )
                        delta = newly_uncovered - newly_covered

                        is_tabu = (
                            tabu_until.get(add_b, 0) >= step
                            or tabu_until.get(rem_b, 0) >= step
                        )
                        if is_tabu and (len(uncovered) + delta) > 0:
                            continue

                        if delta < best_delta:
                            best_delta = delta
                            best_swaps = [(rem_b, add_b)]
                        elif delta == best_delta:
                            best_swaps.append((rem_b, add_b))

                if not best_swaps:
                    continue

                rem_b, add_b = rng.choice(best_swaps)
                tabu_until[rem_b] = step + self._tabu_tenure
                tabu_until[add_b] = step + self._tabu_tenure

                selected.remove(rem_b)
                selected_set.remove(rem_b)
                for t in block_targets[rem_b]:
                    counts[t] -= 1
                    if counts[t] == 0:
                        uncovered.add(t)

                selected.append(add_b)
                selected_set.add(add_b)
                for t in block_targets[add_b]:
                    counts[t] += 1
                    if counts[t] == 1:
                        uncovered.discard(t)

        raise RuntimeError(
            f"Não convergiu para 20 jogos após {self._max_restarts} reinícios."
        )


def verify_guarantee(
    spec: CoveringDesignSpec,
    games: Sequence[MegaSenaGame],
) -> bool:
    """Prova matematicamente se 100% dos subconjuntos 't' estão cobertos."""
    if not games:
        return False

    covered: set[tuple[int, ...]] = set()
    for game in games:
        covered.update(combinations(game.numbers, spec.guarantee_hits))

    expected_targets = set(combinations(spec.pool_numbers, spec.guarantee_hits))
    return expected_targets.issubset(covered)


class GenerateCoveringGroupUseCase:
    """Gera o 4º grupo do portfólio baseado em Covering Design C(v, 6, t)."""

    def __init__(self, solver: CoveringDesignSolver) -> None:
        self._solver = solver

    def execute(
        self,
        pool_numbers: Sequence[int],
        guarantee_hits: int = 4,
        group_name: str | None = None,
    ) -> GeneratedGroup:
        spec = CoveringDesignSpec(
            pool_numbers=tuple(pool_numbers),
            guarantee_hits=guarantee_hits,
        )
        games = self._solver.solve(spec)

        if not verify_guarantee(spec, games):
            raise RuntimeError("Falha na verificação matemática da cobertura.")

        v = len(spec.pool_numbers)
        resolved_name = (
            group_name
            or f"Grupo 4: Covering Design C({v}, 6, {guarantee_hits}) - {len(games)} jogos"
        )
        return GeneratedGroup(name=resolved_name, games=games)

