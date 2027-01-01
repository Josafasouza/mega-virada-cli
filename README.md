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

## Licença e Copyright

Copyright © 2026 **Josafá de Pinho Souza**. Todos os direitos reservados.  
Distribuído sob a licença MIT. Consulte o arquivo [LICENSE](LICENSE) para mais detalhes.
