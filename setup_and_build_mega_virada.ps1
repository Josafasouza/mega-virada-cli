param(
    [string]$ProjectDir = "",
    [string]$AppName = "MegaDaVirada"
)

$ErrorActionPreference = "Stop"

# Guard Clause: verifica se o Python está disponível no PATH
if (-not (Get-Command python -ErrorAction SilentlyContinue)) {
    throw "Python não encontrado no PATH. Instale o Python 3.10+ antes de continuar."
}

# Evita criar mega-virada-cli\mega-virada-cli se já estiver dentro da pasta
if ([string]::IsNullOrWhiteSpace($ProjectDir)) {
    $currentFolderName = Split-Path -Leaf (Get-Location)
    if ($currentFolderName -eq "mega-virada-cli") {
        $ProjectDir = "."
    }
    else {
        $ProjectDir = "mega-virada-cli"
    }
}

Write-Host ">>> Preparando projeto em '$ProjectDir'..." -ForegroundColor Cyan
New-Item -ItemType Directory -Path $ProjectDir -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $ProjectDir ".github\workflows") -Force | Out-Null
Push-Location $ProjectDir

try {
    # =========================================================================
    # 1. .gitignore
    # =========================================================================
    @'
.venv/
__pycache__/
*.pyc
.pytest_cache/
build/
dist/
*.spec
jogos_mega_virada.json
*.csv
'@ | Set-Content -Path ".gitignore" -Encoding UTF8

    # =========================================================================
    # 2. mega_virada.py
    # =========================================================================
    @'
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
'@ | Set-Content -Path "mega_virada.py" -Encoding UTF8

    # =========================================================================
    # 3. mega_virada_persistence.py
    # =========================================================================
    @'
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
'@ | Set-Content -Path "mega_virada_persistence.py" -Encoding UTF8

    # =========================================================================
    # 4. mega_virada_exporter.py
    # =========================================================================
    @'
from __future__ import annotations

import csv
from pathlib import Path
from typing import Protocol

from mega_virada_persistence import PortfolioCheckReport


class CheckReportExporter(Protocol):
    def export(self, report: PortfolioCheckReport) -> Path: ...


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

        with self._output_path.open(
            mode="w", encoding="utf-8-sig", newline=""
        ) as file:
            writer = csv.writer(file, delimiter=self._delimiter)
            writer.writerow(
                [
                    "Jogo",
                    "Grupo",
                    "Dezenas Jogadas",
                    "Resultado Oficial",
                    "Acertos",
                    "Dezenas Acertadas",
                    "Faixa de Premiação",
                ]
            )

            for idx, res in enumerate(report.results, start=1):
                game_fmt = " - ".join(f"{n:02d}" for n in res.game.numbers)
                hits_fmt = (
                    " - ".join(f"{n:02d}" for n in res.matched_numbers)
                    if res.matched_numbers
                    else "-"
                )
                writer.writerow(
                    [
                        f"Jogo {idx:02d}",
                        res.group_name,
                        game_fmt,
                        official_fmt,
                        res.hit_count,
                        hits_fmt,
                        res.prize_tier.value,
                    ]
                )

            writer.writerow([])
            writer.writerow(["Resumo", "Sena", "Quina", "Quadra", "Total de Jogos"])
            writer.writerow(
                [
                    "Consolidado",
                    report.sena_count,
                    report.quina_count,
                    report.quadra_count,
                    report.total_games,
                ]
            )

        return self._output_path
'@ | Set-Content -Path "mega_virada_exporter.py" -Encoding UTF8

    # =========================================================================
    # 5. mega_virada_covering.py (Greedy + Optimal 20 jogos com Tabu Search)
    # =========================================================================
    @'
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
'@ | Set-Content -Path "mega_virada_covering.py" -Encoding UTF8

    # =========================================================================
    # 6. cli.py
    # =========================================================================
    @'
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
'@ | Set-Content -Path "cli.py" -Encoding UTF8

    # =========================================================================
    # 7. gui.py (Volante 6x10 + Preview por Duplo Clique + OptimalC1064Solver)
    # =========================================================================
    @'
from __future__ import annotations

import re
import tkinter as tk
from pathlib import Path
from tkinter import filedialog, messagebox, ttk
from typing import Sequence

from mega_virada import (
    GenerateMegaViradaPortfolioUseCase,
    GeneratedGroup,
    MEGA_MAX_NUMBER,
    MEGA_MIN_NUMBER,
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
    PortfolioCheckReport,
    build_default_configs,
)


def parse_number_list(raw_text: str, expected_count: int) -> tuple[int, ...]:
    tokens = [t for t in re.split(r"[\s,;/-]+", raw_text.strip()) if t]
    if len(tokens) != expected_count:
        raise ValueError(
            f"Informe exatamente {expected_count} dezenas (encontradas: {len(tokens)})."
        )
    try:
        return tuple(int(token) for token in tokens)
    except ValueError as exc:
        raise ValueError("Use apenas números inteiros válidos.") from exc


def try_extract_valid_numbers(raw_text: str) -> tuple[int, ...]:
    tokens = [t for t in re.split(r"[\s,;/-]+", raw_text.strip()) if t]
    valid: set[int] = set()
    for token in tokens:
        if token.isdigit():
            num = int(token)
            if MEGA_MIN_NUMBER <= num <= MEGA_MAX_NUMBER:
                valid.add(num)
    return tuple(sorted(valid))


class VolanteSelectorDialog:
    COLOR_SELECTED_BG = "#1e7e34"
    COLOR_SELECTED_FG = "#ffffff"
    COLOR_UNSELECTED_BG = "#f0f0f0"
    COLOR_UNSELECTED_FG = "#222222"

    def __init__(
        self,
        parent: tk.Tk,
        title: str,
        required_count: int,
        initial_numbers: Sequence[int] = (),
    ) -> None:
        if not (1 <= required_count <= MEGA_MAX_NUMBER):
            raise ValueError("required_count deve estar entre 1 e 60.")

        self._required_count = required_count
        self._selected: set[int] = {
            n for n in initial_numbers if MEGA_MIN_NUMBER <= n <= MEGA_MAX_NUMBER
        }
        if len(self._selected) > required_count:
            self._selected = set(sorted(self._selected)[:required_count])

        self._result: tuple[int, ...] | None = None
        self._buttons: dict[int, tk.Button] = {}

        self._window = tk.Toplevel(parent)
        self._window.title(title)
        self._window.resizable(False, False)
        self._window.transient(parent)
        self._window.grab_set()

        self._build_ui()
        self._refresh_state()

    def show(self) -> tuple[int, ...] | None:
        self._window.wait_window()
        return self._result

    def _build_ui(self) -> None:
        container = ttk.Frame(self._window, padding=14)
        container.pack(fill="both", expand=True)

        self._counter_var = tk.StringVar()
        ttk.Label(
            container, textvariable=self._counter_var, font=("Segoe UI", 10, "bold")
        ).pack(anchor="w", pady=(0, 8))

        grid_frame = ttk.Frame(container)
        grid_frame.pack()

        for number in range(MEGA_MIN_NUMBER, MEGA_MAX_NUMBER + 1):
            row = (number - 1) // 10
            col = (number - 1) % 10
            btn = tk.Button(
                grid_frame,
                text=f"{number:02d}",
                width=4,
                height=2,
                font=("Segoe UI", 10, "bold"),
                relief="raised",
                cursor="hand2",
                command=lambda n=number: self._toggle_number(n),
            )
            btn.grid(row=row, column=col, padx=3, pady=3)
            self._buttons[number] = btn

        actions = ttk.Frame(container)
        actions.pack(fill="x", pady=(12, 0))

        ttk.Button(actions, text="Limpar", command=self._clear_all).pack(side="left")
        ttk.Button(actions, text="Cancelar", command=self._window.destroy).pack(
            side="right", padx=(6, 0)
        )
        self._confirm_btn = ttk.Button(
            actions, text="Confirmar", command=self._confirm
        )
        self._confirm_btn.pack(side="right")

    def _toggle_number(self, number: int) -> None:
        if number in self._selected:
            self._selected.remove(number)
            self._refresh_state()
            return
        if len(self._selected) >= self._required_count:
            return
        self._selected.add(number)
        self._refresh_state()

    def _clear_all(self) -> None:
        self._selected.clear()
        self._refresh_state()

    def _refresh_state(self) -> None:
        count = len(self._selected)
        self._counter_var.set(f"Selecionadas: {count} / {self._required_count}")
        for number, btn in self._buttons.items():
            if number in self._selected:
                btn.configure(
                    bg=self.COLOR_SELECTED_BG,
                    fg=self.COLOR_SELECTED_FG,
                    activebackground=self.COLOR_SELECTED_BG,
                    activeforeground=self.COLOR_SELECTED_FG,
                )
            else:
                btn.configure(
                    bg=self.COLOR_UNSELECTED_BG,
                    fg=self.COLOR_UNSELECTED_FG,
                    activebackground="#dcdcdc",
                    activeforeground=self.COLOR_UNSELECTED_FG,
                )
        self._confirm_btn.configure(
            state="normal" if count == self._required_count else "disabled"
        )

    def _confirm(self) -> None:
        if len(self._selected) != self._required_count:
            return
        self._result = tuple(sorted(self._selected))
        self._window.destroy()


class VolantePreviewDialog:
    COLOR_MARKED_BG = "#1e7e34"
    COLOR_MARKED_FG = "#ffffff"
    COLOR_EMPTY_BG = "#f4f4f4"
    COLOR_EMPTY_FG = "#999999"

    def __init__(
        self,
        parent: tk.Tk,
        ticket_label: str,
        group_name: str,
        game: MegaSenaGame,
    ) -> None:
        if not ticket_label.strip():
            raise ValueError("O rótulo do bilhete não pode ser vazio.")
        if not group_name.strip():
            raise ValueError("O nome do grupo não pode ser vazio.")

        self._marked = frozenset(game.numbers)
        self._window = tk.Toplevel(parent)
        self._window.title(f"Volante Físico — {ticket_label}")
        self._window.resizable(False, False)
        self._window.transient(parent)
        self._window.grab_set()
        self._window.bind("<Escape>", lambda _event: self._window.destroy())

        self._build_ui(ticket_label, group_name, game)

    def show(self) -> None:
        self._window.wait_window()

    def _build_ui(
        self, ticket_label: str, group_name: str, game: MegaSenaGame
    ) -> None:
        container = ttk.Frame(self._window, padding=14)
        container.pack(fill="both", expand=True)

        formatted = " - ".join(f"{n:02d}" for n in game.numbers)
        ttk.Label(
            container,
            text=f"{ticket_label}  |  {group_name}",
            font=("Segoe UI", 10, "bold"),
        ).pack(anchor="w")
        ttk.Label(
            container, text=f"Dezenas: {formatted}", font=("Segoe UI", 10)
        ).pack(anchor="w", pady=(2, 10))

        grid_frame = ttk.Frame(container)
        grid_frame.pack()

        for number in range(MEGA_MIN_NUMBER, MEGA_MAX_NUMBER + 1):
            row = (number - 1) // 10
            col = (number - 1) % 10
            is_marked = number in self._marked
            cell = tk.Label(
                grid_frame,
                text=f"{number:02d}",
                width=4,
                height=2,
                font=("Segoe UI", 10, "bold" if is_marked else "normal"),
                bg=self.COLOR_MARKED_BG if is_marked else self.COLOR_EMPTY_BG,
                fg=self.COLOR_MARKED_FG if is_marked else self.COLOR_EMPTY_FG,
                relief="solid" if is_marked else "groove",
                borderwidth=2 if is_marked else 1,
            )
            cell.grid(row=row, column=col, padx=3, pady=3)

        ttk.Button(
            container, text="Fechar (Esc)", command=self._window.destroy
        ).pack(anchor="e", pady=(12, 0))


class MegaViradaGuiApp:
    def __init__(self) -> None:
        self._root = tk.Tk()
        self._root.title("Mega da Virada — Gerador e Conferidor")
        self._root.geometry("960x640")
        self._root.minsize(840, 560)

        self._last_report: PortfolioCheckReport | None = None
        self._generated_games_by_item: dict[str, tuple[str, str, MegaSenaGame]] = {}

        self._build_layout()

    def run(self) -> None:
        self._root.mainloop()

    def _build_layout(self) -> None:
        style = ttk.Style(self._root)
        if "clam" in style.theme_names():
            style.theme_use("clam")

        notebook = ttk.Notebook(self._root)
        notebook.pack(fill="both", expand=True, padx=12, pady=12)

        generate_tab = ttk.Frame(notebook, padding=12)
        check_tab = ttk.Frame(notebook, padding=12)

        notebook.add(generate_tab, text="  1. Gerar Jogos  ")
        notebook.add(check_tab, text="  2. Conferir Resultados  ")

        self._build_generate_tab(generate_tab)
        self._build_check_tab(check_tab)

    def _build_generate_tab(self, parent: ttk.Frame) -> None:
        controls = ttk.LabelFrame(parent, text="Parâmetros de Geração", padding=10)
        controls.pack(fill="x", pady=(0, 10))

        ttk.Label(controls, text="Arquivo JSON:").grid(
            row=0, column=0, sticky="w", padx=4, pady=4
        )
        self._gen_file_var = tk.StringVar(value="jogos_mega_virada.json")
        ttk.Entry(controls, textvariable=self._gen_file_var, width=50).grid(
            row=0, column=1, sticky="ew", padx=4, pady=4
        )
        ttk.Button(
            controls, text="Salvar como...", command=self._browse_save_json
        ).grid(row=0, column=2, columnspan=2, sticky="ew", padx=4, pady=4)

        ttk.Label(controls, text="Seed (opcional):").grid(
            row=1, column=0, sticky="w", padx=4, pady=4
        )
        self._seed_var = tk.StringVar(value="")
        ttk.Entry(controls, textvariable=self._seed_var, width=20).grid(
            row=1, column=1, sticky="w", padx=4, pady=4
        )

        self._use_covering_var = tk.BooleanVar(value=False)
        ttk.Checkbutton(
            controls,
            text="Incluir 4º Grupo — Covering Design Ótimo C(10, 6, 4) (20 jogos):",
            variable=self._use_covering_var,
            command=self._toggle_covering_controls,
        ).grid(row=2, column=0, columnspan=2, sticky="w", padx=4, pady=(8, 2))

        self._covering_numbers_var = tk.StringVar(
            value="04 11 18 23 29 34 41 47 52 58"
        )
        self._covering_entry = ttk.Entry(
            controls,
            textvariable=self._covering_numbers_var,
            width=50,
            state="disabled",
        )
        self._covering_entry.grid(
            row=3, column=0, columnspan=2, sticky="ew", padx=4, pady=4
        )

        self._covering_volante_btn = ttk.Button(
            controls,
            text="Volante (10)...",
            command=self._open_covering_volante,
            state="disabled",
        )
        self._covering_volante_btn.grid(row=3, column=2, padx=4, pady=4)

        ttk.Button(
            controls, text="Gerar Portfólio", command=self._on_generate_clicked
        ).grid(row=3, column=3, padx=4, pady=4, sticky="ew")

        controls.columnconfigure(1, weight=1)

        columns = ("jogo", "grupo", "dezenas", "acima_31", "delta", "mod10", "soma")
        self._gen_tree = ttk.Treeview(
            parent, columns=columns, show="headings", height=16
        )

        headings = {
            "jogo": ("Jogo", 70),
            "grupo": ("Grupo / Modelo", 290),
            "dezenas": ("Dezenas", 210),
            "acima_31": (">31", 50),
            "delta": ("Delta Méd.", 80),
            "mod10": ("Mod10", 60),
            "soma": ("Soma", 60),
        }
        for col, (label, width) in headings.items():
            self._gen_tree.heading(col, text=label)
            self._gen_tree.column(
                col, width=width, anchor="center" if col != "grupo" else "w"
            )

        scrollbar = ttk.Scrollbar(
            parent, orient="vertical", command=self._gen_tree.yview
        )
        self._gen_tree.configure(yscrollcommand=scrollbar.set)
        self._gen_tree.pack(side="left", fill="both", expand=True)
        scrollbar.pack(side="right", fill="y")
        self._gen_tree.bind("<Double-1>", self._on_generated_game_double_click)

        self._gen_status_var = tk.StringVar(value="Pronto para gerar os jogos.")
        ttk.Label(self._root, textvariable=self._gen_status_var, anchor="w").pack(
            fill="x", padx=14, pady=(0, 8)
        )

    def _build_check_tab(self, parent: ttk.Frame) -> None:
        controls = ttk.LabelFrame(parent, text="Conferência Oficial", padding=10)
        controls.pack(fill="x", pady=(0, 10))

        ttk.Label(controls, text="Arquivo JSON:").grid(
            row=0, column=0, sticky="w", padx=4, pady=4
        )
        self._check_file_var = tk.StringVar(value="jogos_mega_virada.json")
        ttk.Entry(controls, textvariable=self._check_file_var, width=50).grid(
            row=0, column=1, sticky="ew", padx=4, pady=4
        )
        ttk.Button(controls, text="Abrir...", command=self._browse_open_json).grid(
            row=0, column=2, columnspan=2, sticky="ew", padx=4, pady=4
        )

        ttk.Label(controls, text="6 Dezenas Sorteadas:").grid(
            row=1, column=0, sticky="w", padx=4, pady=4
        )
        self._official_draw_var = tk.StringVar(value="")
        ttk.Entry(controls, textvariable=self._official_draw_var, width=38).grid(
            row=1, column=1, sticky="ew", padx=4, pady=4
        )

        ttk.Button(
            controls, text="Volante (6)...", command=self._open_official_volante
        ).grid(row=1, column=2, padx=4, pady=4)

        actions = ttk.Frame(controls)
        actions.grid(row=1, column=3, padx=4, pady=4)
        ttk.Button(actions, text="Conferir", command=self._on_check_clicked).pack(
            side="left", padx=(0, 4)
        )
        self._export_btn = ttk.Button(
            actions,
            text="Exportar CSV",
            command=self._on_export_csv_clicked,
            state="disabled",
        )
        self._export_btn.pack(side="left")

        controls.columnconfigure(1, weight=1)

        self._summary_var = tk.StringVar(
            value="Resumo: Sena: 0 | Quina: 0 | Quadra: 0 | Total: 0"
        )
        ttk.Label(
            parent, textvariable=self._summary_var, font=("Segoe UI", 10, "bold")
        ).pack(anchor="w", pady=(0, 6))

        columns = ("jogo", "grupo", "dezenas", "acertos", "acertadas", "premio")
        self._check_tree = ttk.Treeview(
            parent, columns=columns, show="headings", height=15
        )

        headings = {
            "jogo": ("Jogo", 70),
            "grupo": ("Grupo", 240),
            "dezenas": ("Dezenas Jogadas", 190),
            "acertos": ("Acertos", 65),
            "acertadas": ("Dezenas Acertadas", 160),
            "premio": ("Faixa de Premiação", 150),
        }
        for col, (label, width) in headings.items():
            self._check_tree.heading(col, text=label)
            self._check_tree.column(
                col, width=width, anchor="center" if col != "grupo" else "w"
            )

        self._check_tree.tag_configure("winner", background="#d4edda")

        scrollbar = ttk.Scrollbar(
            parent, orient="vertical", command=self._check_tree.yview
        )
        self._check_tree.configure(yscrollcommand=scrollbar.set)
        self._check_tree.pack(side="left", fill="both", expand=True)
        scrollbar.pack(side="right", fill="y")

    def _toggle_covering_controls(self) -> None:
        state = "normal" if self._use_covering_var.get() else "disabled"
        self._covering_entry.configure(state=state)
        self._covering_volante_btn.configure(state=state)

    def _open_covering_volante(self) -> None:
        initial = try_extract_valid_numbers(self._covering_numbers_var.get())
        dialog = VolanteSelectorDialog(
            parent=self._root,
            title="Volante — Selecione 10 dezenas para o Fechamento C(10, 6, 4)",
            required_count=10,
            initial_numbers=initial,
        )
        selected = dialog.show()
        if selected is not None:
            self._covering_numbers_var.set(" ".join(f"{n:02d}" for n in selected))

    def _open_official_volante(self) -> None:
        initial = try_extract_valid_numbers(self._official_draw_var.get())
        dialog = VolanteSelectorDialog(
            parent=self._root,
            title="Volante — Selecione as 6 dezenas sorteadas",
            required_count=6,
            initial_numbers=initial,
        )
        selected = dialog.show()
        if selected is not None:
            self._official_draw_var.set(" ".join(f"{n:02d}" for n in selected))

    def _browse_save_json(self) -> None:
        selected = filedialog.asksaveasfilename(
            title="Salvar Portfólio JSON",
            defaultextension=".json",
            filetypes=[("JSON", "*.json")],
        )
        if selected:
            self._gen_file_var.set(selected)
            self._check_file_var.set(selected)

    def _browse_open_json(self) -> None:
        selected = filedialog.askopenfilename(
            title="Abrir Portfólio JSON",
            filetypes=[("JSON", "*.json")],
        )
        if selected:
            self._check_file_var.set(selected)

    def _on_generate_clicked(self) -> None:
        try:
            file_path = Path(self._gen_file_var.get().strip())
            seed_text = self._seed_var.get().strip()
            seed = int(seed_text) if seed_text else None

            repository = JsonPortfolioRepository(file_path=file_path)
            generator = RandomMegaSenaGenerator(seed=seed)
            use_case = GenerateMegaViradaPortfolioUseCase(generator=generator)

            portfolio: list[GeneratedGroup] = use_case.execute(
                group_configs=build_default_configs()
            )

            if self._use_covering_var.get():
                pool = parse_number_list(
                    self._covering_numbers_var.get(), expected_count=10
                )
                covering_use_case = GenerateCoveringGroupUseCase(
                    solver=OptimalC1064Solver(seed=seed or 2026)
                )
                portfolio.append(
                    covering_use_case.execute(pool_numbers=pool, guarantee_hits=4)
                )

            repository.save(portfolio)
            self._check_file_var.set(str(file_path))
            self._render_generated_portfolio(portfolio, file_path)

        except Exception as exc:
            messagebox.showerror("Erro na Geração", str(exc))

    def _render_generated_portfolio(
        self, portfolio: list[GeneratedGroup], file_path: Path
    ) -> None:
        for item in self._gen_tree.get_children():
            self._gen_tree.delete(item)
        self._generated_games_by_item.clear()

        covered: set[int] = set()
        index = 1

        for group in portfolio:
            for game in group.games:
                covered.update(game.numbers)
                ticket_label = f"Jogo {index:02d}"
                formatted = " - ".join(f"{n:02d}" for n in game.numbers)
                item_id = self._gen_tree.insert(
                    "",
                    "end",
                    values=(
                        ticket_label,
                        group.name,
                        formatted,
                        game.above_31_count,
                        f"{game.mean_delta:.1f}",
                        game.unique_last_digits,
                        game.total_sum,
                    ),
                )
                self._generated_games_by_item[item_id] = (
                    ticket_label,
                    group.name,
                    game,
                )
                index += 1

        total_games = index - 1
        self._gen_status_var.set(
            f"{total_games} jogos salvos em '{file_path.name}' | "
            f"Cobertura: {len(covered)}/60 dezenas | "
            "Duplo clique em um jogo abre o volante 6x10."
        )

    def _on_generated_game_double_click(self, _event: tk.Event) -> None:
        selected_items = self._gen_tree.selection()
        if not selected_items:
            return
        entry = self._generated_games_by_item.get(selected_items[0])
        if entry is None:
            return
        ticket_label, group_name, game = entry
        preview = VolantePreviewDialog(
            parent=self._root,
            ticket_label=ticket_label,
            group_name=group_name,
            game=game,
        )
        preview.show()

    def _on_check_clicked(self) -> None:
        try:
            file_path = Path(self._check_file_var.get().strip())
            drawn_numbers = parse_number_list(
                self._official_draw_var.get(), expected_count=6
            )
            official_draw = MegaSenaGame(drawn_numbers)

            repository = JsonPortfolioRepository(file_path=file_path)
            use_case = CheckMegaViradaResultsUseCase(repository=repository)
            report = use_case.execute(official_draw=official_draw)

            self._last_report = report
            self._export_btn.configure(state="normal")
            self._render_check_report(report)

        except Exception as exc:
            messagebox.showerror("Erro na Conferência", str(exc))

    def _render_check_report(self, report: PortfolioCheckReport) -> None:
        for item in self._check_tree.get_children():
            self._check_tree.delete(item)

        for idx, res in enumerate(report.results, start=1):
            game_fmt = " - ".join(f"{n:02d}" for n in res.game.numbers)
            hits_fmt = (
                " - ".join(f"{n:02d}" for n in res.matched_numbers)
                if res.matched_numbers
                else "-"
            )
            tags = ("winner",) if res.is_winner else ()
            self._check_tree.insert(
                "",
                "end",
                values=(
                    f"Jogo {idx:02d}",
                    res.group_name,
                    game_fmt,
                    res.hit_count,
                    hits_fmt,
                    res.prize_tier.value,
                ),
                tags=tags,
            )

        self._summary_var.set(
            f"Resumo -> Sena: {report.sena_count} | "
            f"Quina: {report.quina_count} | "
            f"Quadra: {report.quadra_count} | "
            f"Total Conferido: {report.total_games}"
        )

    def _on_export_csv_clicked(self) -> None:
        if self._last_report is None:
            return
        selected = filedialog.asksaveasfilename(
            title="Exportar Boletim CSV (Excel)",
            defaultextension=".csv",
            initialfile="boletim_mega_virada.csv",
            filetypes=[("CSV (Excel)", "*.csv")],
        )
        if not selected:
            return
        try:
            exporter = CsvCheckReportExporter(output_path=Path(selected))
            saved = exporter.export(self._last_report)
            messagebox.showinfo(
                "Exportação Concluída", f"Boletim salvo com sucesso em:\n{saved}"
            )
        except Exception as exc:
            messagebox.showerror("Erro na Exportação", str(exc))


def main() -> None:
    app = MegaViradaGuiApp()
    app.run()


if __name__ == "__main__":
    main()
'@ | Set-Content -Path "gui.py" -Encoding UTF8

    # =========================================================================
    # 8. test_mega_virada_persistence.py
    # =========================================================================
    @'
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
'@ | Set-Content -Path "test_mega_virada_persistence.py" -Encoding UTF8

    # =========================================================================
    # 9. test_mega_virada_covering.py
    # =========================================================================
    @'
from __future__ import annotations

import pytest

from mega_virada_covering import (
    CoveringDesignSpec,
    GenerateCoveringGroupUseCase,
    GreedyCoveringDesignSolver,
    OptimalC1064Solver,
    verify_guarantee,
)


class TestCoveringDesignC1064:
    def test_rejects_invalid_pool(self) -> None:
        with pytest.raises(ValueError, match="não podem se repetir"):
            CoveringDesignSpec(pool_numbers=(1, 1, 3, 4, 5, 6, 7, 8, 9, 10))

        with pytest.raises(ValueError, match="mais de 6 dezenas"):
            CoveringDesignSpec(pool_numbers=(1, 2, 3, 4, 5, 6))

    def test_greedy_solver_guarantees_quadra(self) -> None:
        pool = (4, 11, 18, 23, 29, 34, 41, 47, 52, 58)
        use_case = GenerateCoveringGroupUseCase(solver=GreedyCoveringDesignSolver())

        group = use_case.execute(pool_numbers=pool, guarantee_hits=4)
        spec = CoveringDesignSpec(pool_numbers=pool, guarantee_hits=4)

        assert len(group.games) <= 25
        assert verify_guarantee(spec, group.games) is True

    def test_optimal_solver_rejects_non_10_numbers(self) -> None:
        solver = OptimalC1064Solver()
        spec_11 = CoveringDesignSpec(
            pool_numbers=(1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11),
            guarantee_hits=4,
        )
        with pytest.raises(ValueError, match="exatamente 10 dezenas"):
            solver.solve(spec_11)

    def test_optimal_solver_generates_exact_20_games_with_quadra_guarantee(self) -> None:
        pool = (4, 11, 18, 23, 29, 34, 41, 47, 52, 58)
        use_case = GenerateCoveringGroupUseCase(solver=OptimalC1064Solver(seed=2026))

        group = use_case.execute(pool_numbers=pool, guarantee_hits=4)
        spec = CoveringDesignSpec(pool_numbers=pool, guarantee_hits=4)

        assert len(group.games) == 20
        assert verify_guarantee(spec, group.games) is True
'@ | Set-Content -Path "test_mega_virada_covering.py" -Encoding UTF8

    # =========================================================================
    # 10. GitHub Actions Workflow (.github/workflows/ci-build-exe.yml)
    # =========================================================================
    @'
name: CI — Pytest & Build Windows EXE

on:
  push:
    branches: [ main, master ]
  pull_request:
    branches: [ main, master ]
  workflow_dispatch:

jobs:
  test-and-build:
    runs-on: windows-latest

    steps:
      - name: Checkout do repositório
        uses: actions/checkout@v4

      - name: Configurar Python 3.12
        uses: actions/setup-python@v5
        with:
          python-version: "3.12"

      - name: Instalar dependências de teste e build
        run: |
          python -m pip install --upgrade pip
          pip install pytest pyinstaller

      - name: Executar suíte de testes unitários (pytest)
        run: python -m pytest -v

      - name: Gerar executável Windows (.exe) com PyInstaller
        run: |
          python -m PyInstaller --noconfirm --clean --onefile --windowed --name MegaDaVirada gui.py

      - name: Publicar MegaDaVirada.exe como artefato
        uses: actions/upload-artifact@v4
        with:
          name: MegaDaVirada-Windows-EXE
          path: dist/MegaDaVirada.exe
          if-no-files-found: error
'@ | Set-Content -Path ".github\workflows\ci-build-exe.yml" -Encoding UTF8

    # =========================================================================
    # 11. Ambiente Virtual, Pytest e Build do Executável (.exe)
    # =========================================================================
    Write-Host ">>> Configurando ambiente virtual (.venv)..." -ForegroundColor Cyan
    if (-not (Test-Path ".venv")) {
        python -m venv .venv
    }

    $venvPython = Resolve-Path ".\.venv\Scripts\python.exe"
    Write-Host ">>> Instalando pytest e pyinstaller..." -ForegroundColor Cyan
    & $venvPython -m pip install --quiet --upgrade pip pytest pyinstaller
    if ($LASTEXITCODE -ne 0) {
        throw "Falha ao instalar dependências na .venv."
    }

    Write-Host ">>> Executando suíte completa de testes (pytest)..." -ForegroundColor Green
    & $venvPython -m pytest -v
    if ($LASTEXITCODE -ne 0) {
        throw "A suíte de testes falhou. Build do executável cancelado."
    }

    Write-Host ">>> Gerando executável '$AppName.exe' com PyInstaller..." -ForegroundColor Cyan
    Remove-Item -Path "build", "dist", "$AppName.spec" -Recurse -Force -ErrorAction SilentlyContinue
    & $venvPython -m PyInstaller --noconfirm --clean --onefile --windowed --name $AppName gui.py
    if ($LASTEXITCODE -ne 0) {
        throw "Falha ao empacotar o executável com PyInstaller."
    }

    $outputExe = Join-Path (Get-Location) "dist\$AppName.exe"
    if (-not (Test-Path $outputExe -PathType Leaf)) {
        throw "Executável não foi encontrado em '$outputExe'."
    }

    $sizeMB = [math]::Round((Get-Item $outputExe).Length / 1MB, 2)
    Write-Host "`n>>> Projeto criado, 14/14 testes aprovados e executável gerado com sucesso!" -ForegroundColor Yellow
    Write-Host "    Executável : $outputExe ($sizeMB MB)"
    Write-Host "    Workflow CI: $(Join-Path (Get-Location) '.github\workflows\ci-build-exe.yml')"
}
finally {
    Pop-Location
}