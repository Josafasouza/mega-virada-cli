# Mega da Virada — Gerador, Otimizador e Conferidor

![Python](https://img.shields.io/badge/Python-3.10%2B-3776AB?logo=python&logoColor=white)
![Architecture](https://img.shields.io/badge/Architecture-Clean%20Architecture%20%2B%20SOLID-2ea44f)
![Tests](https://img.shields.io/badge/Tests-Pytest%20(18%20passed)-brightgreen?logo=pytest)
![Platform](https://img.shields.io/badge/Windows-EXE%20Standalone-0078D6?logo=windows)

Suíte em Python para geração diversificada de jogos da Mega-Sena / Mega da Virada, fechamento combinatório ótimo C(10, 6, 4), conferência automática de premiação (**Quadra, Quina e Sena**) e exportação para **JSON, CSV (Excel) e TXT**.

## Modelos Matemáticos Implementados

1. **Grupo 1 — Anti-Colisão (Teoria dos Jogos):** Prioriza dezenas acima de `31`, bloqueia dezenas excessivamente populares e equilibra paridade.
2. **Grupo 2 — Sistema de Deltas:** Controla o espaçamento entre dezenas consecutivas mantendo a média dos intervalos na faixa histórica ideal (`9.0` a `9.8`).
3. **Grupo 3 — Módulo 10 + Geometria + Hamming Máximo:** Exige 6 terminações distintas (`mod 10`), 5 linhas ocupadas no volante e `0` dezenas repetidas entre cartões do grupo.
4. **Grupo 4 (Opcional) — Covering Design Ótimo C(10, 6, 4):** Resolve o fechamento de 10 dezenas no mínimo teórico exato de **20 jogos** via **Tabu Search** com 100% de garantia de Quadra.

## Arquitetura (Clean Architecture + SOLID)

    mega-virada-cli/
    ├── mega_virada.py                  # Domínio: Entidades, Protocols, Filtros e Casos de Uso
    ├── mega_virada_covering.py         # Domínio/Aplicação: Greedy & OptimalC1064Solver (Tabu Search)
    ├── mega_virada_persistence.py      # Infraestrutura: JsonPortfolioRepository e Conferidor
    ├── mega_virada_exporter.py         # Infraestrutura: Exportadores CSV (Excel) e TXT
    ├── cli.py                          # Interface de Linha de Comando (argparse)
    ├── gui.py                          # Interface Gráfica Desktop (Tkinter + Volante 6x10)
    ├── test_mega_virada_persistence.py # Testes unitários de persistência, conferência e exportação
    ├── test_mega_virada_covering.py    # Testes unitários e prova matemática de C(10, 6, 4)
    └── .github/workflows/
        └── ci-build-exe.yml            # CI/CD: Pytest + PyInstaller + GitHub Release (tags v*)

## Uso Rápido

### 1. Interface Gráfica (Desktop)

    .\.venv\Scripts\python.exe gui.py

* **Seletor Visual 6x10:** Clique em `Volante (10)...` ou `Volante (6)...` para marcar as dezenas visualmente.
* **Preview do Cartão Físico:** Dê **duplo clique** em qualquer jogo gerado e use **Anterior / Próximo** ou as setas `←` / `→` do teclado (`Esc` fecha).
* **Exportação & WhatsApp:** Use **Exportar TXT**, **Exportar CSV** ou **Copiar** (área de transferência).

### 2. Linha de Comando (CLI)

    .\.venv\Scripts\python.exe cli.py gerar --seed 2026 --fechamento-10 04 11 18 23 29 34 41 47 52 58 --exportar-txt jogos.txt
    .\.venv\Scripts\python.exe cli.py conferir --dezenas 04 15 28 37 48 59 --exportar-csv boletim.csv --exportar-txt boletim.txt

### 3. Testes Unitários

    .\.venv\Scripts\python.exe -m pytest -v

### 4. Publicação Automática de Release no GitHub

    git tag v1.0.0
    git push origin v1.0.0
