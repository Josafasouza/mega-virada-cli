param(
    [string]$AppName = "MegaDaVirada"
)

$ErrorActionPreference = "Stop"

# Guard Clauses
if (-not (Test-Path "mega_virada.py" -PathType Leaf)) {
    throw "Execute este script dentro da pasta raiz do projeto ('mega-virada-cli')."
}

$venvPython = Resolve-Path ".\.venv\Scripts\python.exe" -ErrorAction SilentlyContinue
if (-not $venvPython) {
    throw "Ambiente virtual '.venv' não encontrado."
}

New-Item -ItemType Directory -Path "assets" -Force | Out-Null
New-Item -ItemType Directory -Path ".github\workflows" -Force | Out-Null

# =============================================================================
# 1. Gerar ícone personalizado assets/mega_virada.ico (Python puro, 32x32)
# =============================================================================
Write-Host ">>> Gerando ícone personalizado em assets\mega_virada.ico..." -ForegroundColor Cyan
@'
from __future__ import annotations

import struct
from pathlib import Path


def generate_lottery_ico(output_path: Path) -> None:
    size = 32
    pixels = bytearray()

    # Desenha um círculo verde-esmeralda com borda dourada e ponto central branco
    cx = cy = (size - 1) / 2.0
    for y in range(size - 1, -1, -1):  # BMP dentro de ICO é bottom-up
        for x in range(size):
            dist = ((x - cx) ** 2 + (y - cy) ** 2) ** 0.5
            if dist <= 6.0:
                # Centro branco (trevo/bola)
                b, g, r, a = 255, 255, 255, 255
            elif dist <= 12.5:
                # Verde Mega-Sena (#1e7e34)
                b, g, r, a = 52, 126, 30, 255
            elif dist <= 15.0:
                # Borda dourada (#f5c518)
                b, g, r, a = 24, 197, 245, 255
            else:
                # Fundo transparente
                b, g, r, a = 0, 0, 0, 0
            pixels.extend((b, g, r, a))

    # Máscara AND (1 bit por pixel, 4 bytes por linha para 32px)
    and_mask = bytes(size * 4)

    # BITMAPINFOHEADER (40 bytes)
    bmp_header = struct.pack(
        "<IIIHHIIIIII",
        40,              # biSize
        size,            # biWidth
        size * 2,        # biHeight (XOR + AND)
        1,               # biPlanes
        32,              # biBitCount (BGRA)
        0,               # biCompression (BI_RGB)
        len(pixels) + len(and_mask),
        0, 0, 0, 0,
    )

    image_data = bmp_header + bytes(pixels) + and_mask

    # ICONDIR (6 bytes) + ICONDIRENTRY (16 bytes)
    icon_dir = struct.pack("<HHH", 0, 1, 1)
    icon_entry = struct.pack(
        "<BBBBHHII",
        size, size, 0, 0, 1, 32, len(image_data), 22
    )

    output_path.parent.mkdir(parents=True, exist_ok=True)
    output_path.write_bytes(icon_dir + icon_entry + image_data)


if __name__ == "__main__":
    generate_lottery_ico(Path("assets/mega_virada.ico"))
'@ | Set-Content -Path "assets\generate_icon.py" -Encoding UTF8

& $venvPython "assets\generate_icon.py"
Remove-Item "assets\generate_icon.py" -Force

# =============================================================================
# 2. Módulo Lotofácil (lotofacil.py) — Clean Architecture + SOLID
# =============================================================================
Write-Host ">>> Criando módulo lotofacil.py..." -ForegroundColor Cyan
@'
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
'@ | Set-Content -Path "lotofacil.py" -Encoding UTF8

# =============================================================================
# 3. Testes Unitários da Lotofácil (test_lotofacil.py)
# =============================================================================
Write-Host ">>> Criando test_lotofacil.py..." -ForegroundColor Cyan
@'
from __future__ import annotations

import pytest

from lotofacil import (
    CompositeLotofacilFilter,
    FrameFilter,
    GenerateLotofacilPortfolioUseCase,
    LotofacilGame,
    OddParityFilter,
    RandomLotofacilGenerator,
    RepeatedFromLastDrawFilter,
    SumRangeFilter,
    format_lotofacil_as_text,
)


class TestLotofacilDomain:
    def test_rejects_invalid_game(self) -> None:
        with pytest.raises(ValueError, match="exatamente 15"):
            LotofacilGame((1, 2, 3, 4, 5))

        with pytest.raises(ValueError, match="entre 1 e 25"):
            LotofacilGame((1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 26))

    def test_generates_filtered_lotofacil_portfolio(self) -> None:
        last_draw = LotofacilGame(
            (1, 2, 4, 5, 7, 9, 11, 12, 14, 16, 18, 20, 22, 23, 25)
        )
        composite = CompositeLotofacilFilter(
            filters=[
                FrameFilter(min_frame=9, max_frame=11),
                OddParityFilter(min_odds=7, max_odds=9),
                SumRangeFilter(min_sum=180, max_sum=210),
                RepeatedFromLastDrawFilter(
                    last_draw=last_draw, min_repeated=8, max_repeated=10
                ),
            ]
        )
        use_case = GenerateLotofacilPortfolioUseCase(
            generator=RandomLotofacilGenerator(seed=2026)
        )
        games = use_case.execute(quantity=5, game_filter=composite)

        assert len(games) == 5
        for g in games:
            assert 9 <= g.frame_count <= 11
            assert 7 <= g.odd_count <= 9
            assert 180 <= g.total_sum <= 210
            assert 8 <= g.repeated_from(last_draw) <= 10

        txt = format_lotofacil_as_text(games, last_draw=last_draw)
        assert "LOTOFÁCIL - PORTFÓLIO DE JOGOS FILTRADOS" in txt
        assert "Total: 5 jogos" in txt
'@ | Set-Content -Path "test_lotofacil.py" -Encoding UTF8

# =============================================================================
# 4. Atualizar gui.py adicionando a Aba 3: Lotofácil
# =============================================================================
Write-Host ">>> Atualizando gui.py com a Aba 3 (Lotofácil)..." -ForegroundColor Cyan
$guiCode = Get-Content -Path "gui.py" -Raw -Encoding UTF8

if ($guiCode -notmatch "from lotofacil import") {
    $lotofacilImports = @'
from lotofacil import (
    CompositeLotofacilFilter,
    FrameFilter,
    GenerateLotofacilPortfolioUseCase,
    LotofacilFilter,
    LotofacilGame,
    OddParityFilter,
    RandomLotofacilGenerator,
    RepeatedFromLastDrawFilter,
    SumRangeFilter,
    format_lotofacil_as_text,
)
'@
    $guiCode = $guiCode -replace "(from mega_virada import \()", "$lotofacilImports`r`n`$1"
    $guiCode = $guiCode -replace "self\._last_report: PortfolioCheckReport \| None = None", "self._last_report: PortfolioCheckReport | None = None`r`n        self._last_lotofacil_games: tuple[LotofacilGame, ...] | None = None`r`n        self._last_lotofacil_ref: LotofacilGame | None = None"
    $guiCode = $guiCode -replace 'notebook\.add\(check_tab, text="  2\. Conferir Resultados  "\)', 'notebook.add(check_tab, text="  2. Conferir Resultados  ")' + "`r`n        lotofacil_tab = ttk.Frame(notebook, padding=12)`r`n        notebook.add(lotofacil_tab, text=`"  3. Lotofácil  `")"
    $guiCode = $guiCode -replace "self\._build_check_tab\(check_tab\)", "self._build_check_tab(check_tab)`r`n        self._build_lotofacil_tab(lotofacil_tab)"

    $lotofacilMethods = @'

    def _build_lotofacil_tab(self, parent: ttk.Frame) -> None:
        controls = ttk.LabelFrame(parent, text="Filtros Estatísticos — Lotofácil (15 dezenas)", padding=10)
        controls.pack(fill="x", pady=(0, 10))

        ttk.Label(controls, text="Qtd. Jogos:").grid(row=0, column=0, sticky="w", padx=4, pady=4)
        self._lf_qty_var = tk.StringVar(value="10")
        ttk.Entry(controls, textvariable=self._lf_qty_var, width=8).grid(row=0, column=1, sticky="w", padx=4, pady=4)

        ttk.Label(controls, text="Moldura (mín-máx):").grid(row=0, column=2, sticky="w", padx=4, pady=4)
        self._lf_frame_var = tk.StringVar(value="9-11")
        ttk.Entry(controls, textvariable=self._lf_frame_var, width=10).grid(row=0, column=3, sticky="w", padx=4, pady=4)

        ttk.Label(controls, text="Ímpares (mín-máx):").grid(row=0, column=4, sticky="w", padx=4, pady=4)
        self._lf_odds_var = tk.StringVar(value="7-9")
        ttk.Entry(controls, textvariable=self._lf_odds_var, width=10).grid(row=0, column=5, sticky="w", padx=4, pady=4)

        ttk.Label(controls, text="Soma (mín-máx):").grid(row=1, column=0, sticky="w", padx=4, pady=4)
        self._lf_sum_var = tk.StringVar(value="180-210")
        ttk.Entry(controls, textvariable=self._lf_sum_var, width=12).grid(row=1, column=1, sticky="w", padx=4, pady=4)

        ttk.Label(controls, text="Repetidas (mín-máx):").grid(row=1, column=2, sticky="w", padx=4, pady=4)
        self._lf_rep_var = tk.StringVar(value="8-10")
        ttk.Entry(controls, textvariable=self._lf_rep_var, width=10).grid(row=1, column=3, sticky="w", padx=4, pady=4)

        ttk.Label(controls, text="Seed (opcional):").grid(row=1, column=4, sticky="w", padx=4, pady=4)
        self._lf_seed_var = tk.StringVar(value="")
        ttk.Entry(controls, textvariable=self._lf_seed_var, width=10).grid(row=1, column=5, sticky="w", padx=4, pady=4)

        ttk.Label(controls, text="Último Concurso (15 dez., opcional):").grid(row=2, column=0, columnspan=2, sticky="w", padx=4, pady=4)
        self._lf_last_draw_var = tk.StringVar(value="")
        ttk.Entry(controls, textvariable=self._lf_last_draw_var, width=48).grid(row=2, column=2, columnspan=4, sticky="ew", padx=4, pady=4)

        lf_actions = ttk.Frame(controls)
        lf_actions.grid(row=3, column=0, columnspan=6, sticky="e", padx=4, pady=(6, 0))
        ttk.Button(lf_actions, text="Gerar Lotofácil", command=self._on_generate_lotofacil_clicked).pack(side="left", padx=(0, 4))
        self._lf_export_txt_btn = ttk.Button(lf_actions, text="Exportar TXT", command=self._on_export_lotofacil_txt_clicked, state="disabled")
        self._lf_export_txt_btn.pack(side="left", padx=(0, 4))
        self._lf_copy_btn = ttk.Button(lf_actions, text="Copiar", command=self._on_copy_lotofacil_clicked, state="disabled")
        self._lf_copy_btn.pack(side="left")

        controls.columnconfigure(5, weight=1)

        columns = ("jogo", "dezenas", "moldura", "impares", "soma", "repetidas")
        self._lf_tree = ttk.Treeview(parent, columns=columns, show="headings", height=15)
        headings = {
            "jogo": ("Jogo", 70),
            "dezenas": ("15 Dezenas", 460),
            "moldura": ("Moldura", 75),
            "impares": ("Ímpares", 75),
            "soma": ("Soma", 70),
            "repetidas": ("Repetidas", 80),
        }
        for col, (label, width) in headings.items():
            self._lf_tree.heading(col, text=label)
            self._lf_tree.column(col, width=width, anchor="center")

        scrollbar = ttk.Scrollbar(parent, orient="vertical", command=self._lf_tree.yview)
        self._lf_tree.configure(yscrollcommand=scrollbar.set)
        self._lf_tree.pack(side="left", fill="both", expand=True)
        scrollbar.pack(side="right", fill="y")

    def _parse_range(self, raw: str, label: str) -> tuple[int, int]:
        parts = [p.strip() for p in raw.split("-") if p.strip()]
        if len(parts) != 2:
            raise ValueError(f"Use o formato mín-máx em '{label}' (ex: 9-11).")
        return int(parts[0]), int(parts[1])

    def _on_generate_lotofacil_clicked(self) -> None:
        try:
            qty = int(self._lf_qty_var.get().strip())
            min_f, max_f = self._parse_range(self._lf_frame_var.get(), "Moldura")
            min_o, max_o = self._parse_range(self._lf_odds_var.get(), "Ímpares")
            min_s, max_s = self._parse_range(self._lf_sum_var.get(), "Soma")
            seed_txt = self._lf_seed_var.get().strip()
            seed = int(seed_txt) if seed_txt else None

            filters: list[LotofacilFilter] = [
                FrameFilter(min_frame=min_f, max_frame=max_f),
                OddParityFilter(min_odds=min_o, max_odds=max_o),
                SumRangeFilter(min_sum=min_s, max_sum=max_s),
            ]

            last_draw_obj: LotofacilGame | None = None
            raw_last = self._lf_last_draw_var.get().strip()
            if raw_last:
                last_nums = parse_number_list(raw_last, expected_count=15)
                last_draw_obj = LotofacilGame(last_nums)
                min_r, max_r = self._parse_range(self._lf_rep_var.get(), "Repetidas")
                filters.append(
                    RepeatedFromLastDrawFilter(
                        last_draw=last_draw_obj, min_repeated=min_r, max_repeated=max_r
                    )
                )

            use_case = GenerateLotofacilPortfolioUseCase(
                generator=RandomLotofacilGenerator(seed=seed)
            )
            games = use_case.execute(
                quantity=qty, game_filter=CompositeLotofacilFilter(filters)
            )

            self._last_lotofacil_games = games
            self._last_lotofacil_ref = last_draw_obj
            self._lf_export_txt_btn.configure(state="normal")
            self._lf_copy_btn.configure(state="normal")

            for item in self._lf_tree.get_children():
                self._lf_tree.delete(item)

            for idx, g in enumerate(games, start=1):
                dezenas = " - ".join(f"{n:02d}" for n in g.numbers)
                rep = g.repeated_from(last_draw_obj) if last_draw_obj else "-"
                self._lf_tree.insert(
                    "", "end",
                    values=(f"Jogo {idx:02d}", dezenas, g.frame_count, g.odd_count, g.total_sum, rep),
                )
        except Exception as exc:
            messagebox.showerror("Erro na Lotofácil", str(exc))

    def _on_export_lotofacil_txt_clicked(self) -> None:
        if not self._last_lotofacil_games:
            return
        selected = filedialog.asksaveasfilename(
            title="Exportar Jogos Lotofácil em TXT",
            defaultextension=".txt",
            initialfile="jogos_lotofacil.txt",
            filetypes=[("Texto (*.txt)", "*.txt")],
        )
        if not selected:
            return
        try:
            content = format_lotofacil_as_text(
                self._last_lotofacil_games, last_draw=self._last_lotofacil_ref
            )
            Path(selected).write_text(content, encoding="utf-8")
            messagebox.showinfo("Exportação Concluída", f"Arquivo TXT salvo em:\n{selected}")
        except Exception as exc:
            messagebox.showerror("Erro na Exportação", str(exc))

    def _on_copy_lotofacil_clicked(self) -> None:
        if not self._last_lotofacil_games:
            return
        text = format_lotofacil_as_text(
            self._last_lotofacil_games, last_draw=self._last_lotofacil_ref
        )
        self._root.clipboard_clear()
        self._root.clipboard_append(text)
        self._root.update()
        self._gen_status_var.set("Jogos da Lotofácil copiados para a área de transferência!")
'@
    $guiCode = $guiCode -replace "(\r?\ndef main\(\) -> None:)", "$lotofacilMethods`r`n`$1"
    $guiCode | Set-Content -Path "gui.py" -Encoding UTF8
}

# =============================================================================
# 5. Atualizar Workflow do GitHub Actions com --icon=assets/mega_virada.ico
# =============================================================================
Write-Host ">>> Atualizando workflow do GitHub Actions com ícone personalizado..." -ForegroundColor Cyan
@'
name: CI — Pytest, Build & Release Windows EXE

on:
  push:
    branches: [ main, master ]
    tags: [ 'v*' ]
  pull_request:
    branches: [ main, master ]
  workflow_dispatch:

jobs:
  test-and-build:
    runs-on: windows-latest
    permissions:
      contents: write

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
          python -m PyInstaller --noconfirm --clean --onefile --windowed --icon=assets/mega_virada.ico --name MegaDaVirada gui.py

      - name: Gerar SHA256SUMS.txt
        shell: pwsh
        run: |
          $hash = (Get-FileHash -Path "dist\MegaDaVirada.exe" -Algorithm SHA256).Hash
          "$hash  MegaDaVirada.exe" | Set-Content -Path "dist\SHA256SUMS.txt" -Encoding ASCII

      - name: Publicar artefato no Actions
        uses: actions/upload-artifact@v4
        with:
          name: MegaDaVirada-Windows-EXE
          path: |
            dist/MegaDaVirada.exe
            dist/SHA256SUMS.txt
          if-no-files-found: error

      - name: Publicar GitHub Release (Tag v*)
        if: startsWith(github.ref, 'refs/tags/v')
        uses: softprops/action-gh-release@v2
        with:
          files: |
            dist/MegaDaVirada.exe
            dist/SHA256SUMS.txt
          generate_release_notes: true
'@ | Set-Content -Path ".github\workflows\ci-build-exe.yml" -Encoding UTF8

# =============================================================================
# 6. Atualizar README.md com Badge Dinâmico de CI + Lotofácil
# =============================================================================
Write-Host ">>> Atualizando README.md com badge dinâmico de CI..." -ForegroundColor Cyan
@'
# Mega da Virada & Lotofácil — Gerador, Otimizador e Conferidor

[![CI — Pytest, Build & Release Windows EXE](https://github.com/Josafasouza/mega-virada-cli/actions/workflows/ci-build-exe.yml/badge.svg)](https://github.com/Josafasouza/mega-virada-cli/actions/workflows/ci-build-exe.yml)
![Python](https://img.shields.io/badge/Python-3.10%2B-3776AB?logo=python&logoColor=white)
![Architecture](https://img.shields.io/badge/Architecture-Clean%20Architecture%20%2B%20SOLID-2ea44f)
![Platform](https://img.shields.io/badge/Windows-EXE%20Standalone-0078D6?logo=windows)

Suíte em Python para geração diversificada de jogos da **Mega da Virada** (com fechamento combinatório ótimo C(10, 6, 4) de 20 jogos via Tabu Search), **Lotofácil** (filtros de Moldura, Ímpares, Soma e Repetidas), conferência automática de premiação e exportação para **JSON, CSV (Excel) e TXT**.

## Funcionalidades Principais

* **Mega da Virada (Aba 1):** Anti-Colisão, Sistema de Deltas, Módulo 10 + Geometria e Fechamento Ótimo C(10, 6, 4) com 20 jogos.
* **Conferência Oficial (Aba 2):** Identificação de Quadra, Quina e Sena com exportação para CSV (Excel) e TXT.
* **Lotofácil (Aba 3):** Filtros configuráveis de Moldura (9-11), Ímpares (7-9), Soma (180-210) e Repetidas do último concurso (8-10), com exportação TXT e cópia para área de transferência.
* **Volante Visual 6x10:** Seleção interativa e preview com navegação por botões e setas do teclado (`←` / `→` / `Esc`).
* **Executável Standalone:** Empacotado com ícone próprio (`assets/mega_virada.ico`) e publicado automaticamente nas Releases do GitHub via tags `v*`.

## Uso Rápido

    # Interface Gráfica
    .\.venv\Scripts\python.exe gui.py

    # Testes Unitários
    .\.venv\Scripts\python.exe -m pytest -v

    # Nova Release Automática
    git tag v1.1.0
    git push origin v1.1.0
'@ | Set-Content -Path "README.md" -Encoding UTF8

# =============================================================================
# 7. Executar Pytest + Recompilar EXE com o novo ícone
# =============================================================================
Write-Host ">>> Executando suíte completa de testes (pytest)..." -ForegroundColor Green
& $venvPython -m pytest -v
if ($LASTEXITCODE -ne 0) {
    throw "A suíte de testes falhou. Build cancelado."
}

Write-Host ">>> Recompilando '$AppName.exe' com ícone personalizado..." -ForegroundColor Cyan
Remove-Item -Path "build", "dist", "$AppName.spec" -Recurse -Force -ErrorAction SilentlyContinue
& $venvPython -m PyInstaller --noconfirm --clean --onefile --windowed --icon=assets/mega_virada.ico --name $AppName gui.py
if ($LASTEXITCODE -ne 0) {
    throw "Falha ao empacotar o executável com PyInstaller."
}

$outputExe = Join-Path (Get-Location) "dist\$AppName.exe"
$sizeMB = [math]::Round((Get-Item $outputExe).Length / 1MB, 2)
Write-Host "`n>>> v1.1.0 pronta! Testes aprovados e executável atualizado com ícone." -ForegroundColor Yellow
Write-Host "    Executável : $outputExe ($sizeMB MB)"