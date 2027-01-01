# Copyright (c) 2026 Josafá de Pinho Souza. All rights reserved.
from __future__ import annotations

import re
import tkinter as tk
from pathlib import Path
from tkinter import filedialog, messagebox, ttk
from typing import Sequence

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
from mega_virada_exporter import (
    CsvCheckReportExporter,
    TxtCheckReportExporter,
    TxtPortfolioExporter,
    format_portfolio_as_text,
)
from mega_virada_persistence import (
    CheckMegaViradaResultsUseCase,
    JsonPortfolioRepository,
    PortfolioCheckReport,
    build_default_configs,
)

PreviewEntry = tuple[str, str, MegaSenaGame]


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
    """
    Diálogo modal somente leitura (grade 6x10) com navegação Anterior/Próximo
    e atalhos de teclado (←, →, Esc) para folhear todos os cartões gerados.
    """

    COLOR_MARKED_BG = "#1e7e34"
    COLOR_MARKED_FG = "#ffffff"
    COLOR_EMPTY_BG = "#f4f4f4"
    COLOR_EMPTY_FG = "#999999"

    def __init__(
        self,
        parent: tk.Tk,
        entries: Sequence[PreviewEntry],
        start_index: int = 0,
    ) -> None:
        if not entries:
            raise ValueError("A lista de jogos para visualização não pode ser vazia.")
        if not (0 <= start_index < len(entries)):
            raise ValueError("Índice inicial fora do intervalo de jogos.")

        self._entries = tuple(entries)
        self._index = start_index
        self._cells: dict[int, tk.Label] = {}

        self._window = tk.Toplevel(parent)
        self._window.resizable(False, False)
        self._window.transient(parent)
        self._window.grab_set()

        self._window.bind("<Escape>", lambda _event: self._window.destroy())
        self._window.bind("<Left>", lambda _event: self._go_previous())
        self._window.bind("<Right>", lambda _event: self._go_next())

        self._build_ui()
        self._render_current()

    def show(self) -> None:
        self._window.wait_window()

    def _build_ui(self) -> None:
        container = ttk.Frame(self._window, padding=14)
        container.pack(fill="both", expand=True)

        self._header_var = tk.StringVar()
        self._numbers_var = tk.StringVar()

        ttk.Label(
            container, textvariable=self._header_var, font=("Segoe UI", 10, "bold")
        ).pack(anchor="w")
        ttk.Label(
            container, textvariable=self._numbers_var, font=("Segoe UI", 10)
        ).pack(anchor="w", pady=(2, 10))

        grid_frame = ttk.Frame(container)
        grid_frame.pack()

        for number in range(MEGA_MIN_NUMBER, MEGA_MAX_NUMBER + 1):
            row = (number - 1) // 10
            col = (number - 1) % 10
            cell = tk.Label(
                grid_frame,
                text=f"{number:02d}",
                width=4,
                height=2,
            )
            cell.grid(row=row, column=col, padx=3, pady=3)
            self._cells[number] = cell

        nav_frame = ttk.Frame(container)
        nav_frame.pack(fill="x", pady=(12, 0))

        self._prev_btn = ttk.Button(
            nav_frame, text="◀ Anterior (←)", command=self._go_previous
        )
        self._prev_btn.pack(side="left")

        self._next_btn = ttk.Button(
            nav_frame, text="Próximo (→) ▶", command=self._go_next
        )
        self._next_btn.pack(side="left", padx=(6, 0))

        ttk.Button(
            nav_frame, text="Fechar (Esc)", command=self._window.destroy
        ).pack(side="right")

    def _render_current(self) -> None:
        ticket_label, group_name, game = self._entries[self._index]
        marked = frozenset(game.numbers)
        total = len(self._entries)

        self._window.title(
            f"Volante Físico — {ticket_label} ({self._index + 1}/{total})"
        )
        self._header_var.set(
            f"{ticket_label} ({self._index + 1}/{total})  |  {group_name}"
        )
        formatted = " - ".join(f"{n:02d}" for n in game.numbers)
        self._numbers_var.set(f"Dezenas: {formatted}")

        for number, cell in self._cells.items():
            is_marked = number in marked
            cell.configure(
                font=("Segoe UI", 10, "bold" if is_marked else "normal"),
                bg=self.COLOR_MARKED_BG if is_marked else self.COLOR_EMPTY_BG,
                fg=self.COLOR_MARKED_FG if is_marked else self.COLOR_EMPTY_FG,
                relief="solid" if is_marked else "groove",
                borderwidth=2 if is_marked else 1,
            )

        self._prev_btn.configure(state="normal" if self._index > 0 else "disabled")
        self._next_btn.configure(
            state="normal" if self._index < total - 1 else "disabled"
        )

    def _go_previous(self) -> None:
        if self._index <= 0:
            return
        self._index -= 1
        self._render_current()

    def _go_next(self) -> None:
        if self._index >= len(self._entries) - 1:
            return
        self._index += 1
        self._render_current()


class MegaViradaGuiApp:
    def __init__(self) -> None:
        self._root = tk.Tk()
        self._root.title("Mega da Virada — Gerador e Conferidor")
        self._root.geometry("1020x660")
        self._root.minsize(880, 560)

        self._last_portfolio: list[GeneratedGroup] | None = None
        self._last_report: PortfolioCheckReport | None = None
        self._last_lotofacil_games: tuple[LotofacilGame, ...] | None = None
        self._last_lotofacil_ref: LotofacilGame | None = None
        self._generated_entries: list[PreviewEntry] = []
        self._item_to_index: dict[str, int] = {}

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
        lotofacil_tab = ttk.Frame(notebook, padding=12)
        notebook.add(lotofacil_tab, text="  3. Lotofácil  ")

        self._build_generate_tab(generate_tab)
        self._build_check_tab(check_tab)
        self._build_lotofacil_tab(lotofacil_tab)
        ttk.Label(
            self._root,
            text="© 2026 Josafá de Pinho Souza — Todos os direitos reservados",
            anchor="e",
            font=("Segoe UI", 8),
        ).pack(fill="x", padx=14, pady=(0, 6))

    def _build_generate_tab(self, parent: ttk.Frame) -> None:
        controls = ttk.LabelFrame(parent, text="Parâmetros de Geração", padding=10)
        controls.pack(fill="x", pady=(0, 10))

        ttk.Label(controls, text="Arquivo JSON:").grid(
            row=0, column=0, sticky="w", padx=4, pady=4
        )
        self._gen_file_var = tk.StringVar(value="jogos_mega_virada.json")
        ttk.Entry(controls, textvariable=self._gen_file_var, width=48).grid(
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
            width=48,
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

        gen_actions = ttk.Frame(controls)
        gen_actions.grid(row=3, column=3, padx=4, pady=4, sticky="ew")

        ttk.Button(
            gen_actions, text="Gerar Portfólio", command=self._on_generate_clicked
        ).pack(side="left", padx=(0, 4))

        self._export_txt_btn = ttk.Button(
            gen_actions,
            text="Exportar TXT",
            command=self._on_export_portfolio_txt_clicked,
            state="disabled",
        )
        self._export_txt_btn.pack(side="left", padx=(0, 4))

        self._copy_btn = ttk.Button(
            gen_actions,
            text="Copiar",
            command=self._on_copy_portfolio_clicked,
            state="disabled",
        )
        self._copy_btn.pack(side="left")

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
        ttk.Entry(controls, textvariable=self._check_file_var, width=48).grid(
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
        self._export_csv_btn = ttk.Button(
            actions,
            text="Exportar CSV",
            command=self._on_export_csv_clicked,
            state="disabled",
        )
        self._export_csv_btn.pack(side="left", padx=(0, 4))

        self._export_check_txt_btn = ttk.Button(
            actions,
            text="Exportar TXT",
            command=self._on_export_check_txt_clicked,
            state="disabled",
        )
        self._export_check_txt_btn.pack(side="left")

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
            self._last_portfolio = portfolio
            self._export_txt_btn.configure(state="normal")
            self._copy_btn.configure(state="normal")
            self._check_file_var.set(str(file_path))
            self._render_generated_portfolio(portfolio, file_path)

        except Exception as exc:
            messagebox.showerror("Erro na Geração", str(exc))

    def _on_export_portfolio_txt_clicked(self) -> None:
        if not self._last_portfolio:
            return
        selected = filedialog.asksaveasfilename(
            title="Exportar Jogos em TXT",
            defaultextension=".txt",
            initialfile="jogos_mega_virada.txt",
            filetypes=[("Texto (*.txt)", "*.txt")],
        )
        if not selected:
            return
        try:
            exporter = TxtPortfolioExporter(output_path=Path(selected))
            saved = exporter.export(self._last_portfolio)
            messagebox.showinfo(
                "Exportação Concluída", f"Arquivo TXT salvo em:\n{saved}"
            )
        except Exception as exc:
            messagebox.showerror("Erro na Exportação", str(exc))

    def _on_copy_portfolio_clicked(self) -> None:
        if not self._last_portfolio:
            return
        try:
            text = format_portfolio_as_text(self._last_portfolio)
            self._root.clipboard_clear()
            self._root.clipboard_append(text)
            self._root.update()
            self._gen_status_var.set(
                "Jogos copiados para a área de transferência! Pronto para colar no WhatsApp."
            )
        except Exception as exc:
            messagebox.showerror("Erro ao Copiar", str(exc))

    def _render_generated_portfolio(
        self, portfolio: list[GeneratedGroup], file_path: Path
    ) -> None:
        for item in self._gen_tree.get_children():
            self._gen_tree.delete(item)
        self._generated_entries.clear()
        self._item_to_index.clear()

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
                entry_idx = len(self._generated_entries)
                self._generated_entries.append((ticket_label, group.name, game))
                self._item_to_index[item_id] = entry_idx
                index += 1

        total_games = index - 1
        self._gen_status_var.set(
            f"{total_games} jogos salvos em '{file_path.name}' | "
            f"Cobertura: {len(covered)}/60 dezenas | "
            "Duplo clique abre o volante 6x10 (use ← / → para navegar)."
        )

    def _on_generated_game_double_click(self, _event: tk.Event) -> None:
        selected_items = self._gen_tree.selection()
        if not selected_items:
            return
        start_index = self._item_to_index.get(selected_items[0])
        if start_index is None:
            return
        preview = VolantePreviewDialog(
            parent=self._root,
            entries=self._generated_entries,
            start_index=start_index,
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
            self._export_csv_btn.configure(state="normal")
            self._export_check_txt_btn.configure(state="normal")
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
                "Exportação Concluída", f"Boletim CSV salvo com sucesso em:\n{saved}"
            )
        except Exception as exc:
            messagebox.showerror("Erro na Exportação", str(exc))

    def _on_export_check_txt_clicked(self) -> None:
        if self._last_report is None:
            return
        selected = filedialog.asksaveasfilename(
            title="Exportar Boletim TXT",
            defaultextension=".txt",
            initialfile="boletim_mega_virada.txt",
            filetypes=[("Texto (*.txt)", "*.txt")],
        )
        if not selected:
            return
        try:
            exporter = TxtCheckReportExporter(output_path=Path(selected))
            saved = exporter.export(self._last_report)
            messagebox.showinfo(
                "Exportação Concluída", f"Boletim TXT salvo com sucesso em:\n{saved}"
            )
        except Exception as exc:
            messagebox.showerror("Erro na Exportação", str(exc))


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

def main() -> None:
    app = MegaViradaGuiApp()
    app.run()


if __name__ == "__main__":
    main()



