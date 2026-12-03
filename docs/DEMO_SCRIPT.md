# Сценарий демонстрации `code-reviewer` (`cr`) преподавателю

Готовая шпаргалка с командами и кодом для показа программы за 5–7 минут после установки глобального бинарника `cr`.

---

## Блок 0. Подготовка (до начала показа)

Проверить, что глобальный бинарник `cr` установлен и доступен из любой папки:

```bash
cr --version
```

*(Если бинарник ещё не установлен: `uv run python scripts/build_binary.py --checksum && sudo ./install.sh --local dist/code-reviewer`.)*

*(Опционально — только если хотите делать реальные запросы к LLM вживую. Если в аудитории нет интернета, достаточно `--dry-run`, `map`, `pytest` и `benchmark_nfr.py`.)*

```bash
# Вариант А: ключ через переменную окружения
export CODE_REVIEWER_API_KEY="ваш_api_ключ"

# Вариант Б: добавить ключ в пул проекта (после cr init в Блоке 2)
# cr keys add -c "demo"
```

---

## Блок 1. Создание чистого учебного git-репозитория (`/tmp/demo-app`)

Учебный проект расчёта корзины заказов на двух языках MVP:
- `pricing.py` и `checkout.py` — **Python** (Tier A, `stdlib ast`);
- `api.ts` и `cart.ts` — **TypeScript** (Tier B, `tree-sitter`).

### Исходный (чистый) код файлов

**`pricing.py`** (исходная версия — защита от пустого списка и `None` при пустом заказе):
```python
def calc_average_price(prices: list[float], bonuses: list[float] | None = None) -> float | None:
    """Посчитать среднюю цену с учётом бонусов; вернуть None для пустой корзины."""
    if not prices:
        return None
    extra = sum(bonuses) if bonuses else 0.0
    return (sum(prices) + extra) / len(prices)
```

**`checkout.py`** (исходная версия — проверяет `None` от `calc_average_price`):
```python
from pricing import calc_average_price


def format_average_bill(prices: list[float]) -> str:
    """Сформировать строку со средним чеком."""
    avg = calc_average_price(prices)
    if avg is None:
        return "0.00 RUB"
    return f"{avg:.2f} RUB"
```

**`api.ts`** (исходная версия — асинхронный клиент):
```typescript
export interface CartItem {
  title: string;
  price: number;
}

export async function fetchCart(cartId: string): Promise<CartItem[]> {
  const res = await fetch(`/api/carts/${cartId}`);
  return (await res.json()) as CartItem[];
}
```

**`cart.ts`** (исходная версия — корректный вызов с `await`):
```typescript
import { fetchCart } from "./api";

export async function countItems(cartId: string): Promise<number> {
  const items = await fetchCart(cartId);
  return items.length;
}
```

### Команда для моментального создания и первого коммита

```bash
rm -rf /tmp/demo-app && mkdir -p /tmp/demo-app && cd /tmp/demo-app && git init -q

cat <<'EOF' > pricing.py
def calc_average_price(prices: list[float], bonuses: list[float] | None = None) -> float | None:
    """Посчитать среднюю цену с учётом бонусов; вернуть None для пустой корзины."""
    if not prices:
        return None
    extra = sum(bonuses) if bonuses else 0.0
    return (sum(prices) + extra) / len(prices)
EOF

cat <<'EOF' > checkout.py
from pricing import calc_average_price


def format_average_bill(prices: list[float]) -> str:
    """Сформировать строку со средним чеком."""
    avg = calc_average_price(prices)
    if avg is None:
        return "0.00 RUB"
    return f"{avg:.2f} RUB"
EOF

cat <<'EOF' > api.ts
export interface CartItem {
  title: string;
  price: number;
}

export async function fetchCart(cartId: string): Promise<CartItem[]> {
  const res = await fetch(`/api/carts/${cartId}`);
  return (await res.json()) as CartItem[];
}
EOF

cat <<'EOF' > cart.ts
import { fetchCart } from "./api";

export async function countItems(cartId: string): Promise<number> {
  const items = await fetchCart(cartId);
  return items.length;
}
EOF

git add -A && git commit -q -m "initial clean code"
```

---

## Блок 2. Проход 1 — локальная индексация и граф зависимостей (без LLM)

Выполняется прямо внутри `/tmp/demo-app`:

```bash
cr init
cr status
cr map files
cr map outline checkout.py
cr map deps pricing.py --depth 1
cr map deps cart.ts --depth 1
cr map search fetchCart
cr map cycles
```

**Что пояснить преподавателю:**
- Ноль запросов к LLM: `.code-reviewer/map.json` строится локально через `ast` (Python) и `tree-sitter` (TypeScript).
- `cr map deps pricing.py` показывает, что от `pricing.py` зависит `checkout.py`; `cr map deps cart.ts` показывает связь `cart.ts -> api.ts`.

---

## Блок 3. Внесение ошибок и запуск Прохода 2 (`cr check`)

### Кейс 1. Деление на ноль + изменяемый аргумент по умолчанию + утечка токена в `pricing.py`

**Что меняем в `pricing.py`:**
1. Добавляем в начало файла захардкоженный токен оплаты:
   ```python
   PAYMENT_TOKEN = "sk-proj-abcdefghijklmnopqrstuvwxyz123456"
   ```
2. Заменяем сигнатуру и тело `calc_average_price`:
   - **Было:** `bonuses: list[float] | None = None` и проверка `if not prices: return None`
   - **Стало:** изменяемый аргумент `bonuses: list[float] = []`, мутация `bonuses.append(10.0)` и деление `len(prices)` без проверки на пустой список (`ZeroDivisionError`):
     ```python
     def calc_average_price(prices: list[float], bonuses: list[float] = []) -> float:
         """Посчитать среднюю цену с учётом бонусов."""
         bonuses.append(10.0)
         return (sum(prices) + sum(bonuses)) / len(prices)
     ```

**Команда для внесения ошибки в `pricing.py`:**

```bash
cat <<'EOF' > pricing.py
PAYMENT_TOKEN = "sk-proj-abcdefghijklmnopqrstuvwxyz123456"


def calc_average_price(prices: list[float], bonuses: list[float] = []) -> float:
    """Посчитать среднюю цену с учётом бонусов."""
    bonuses.append(10.0)
    return (sum(prices) + sum(bonuses)) / len(prices)
EOF
```

**Запуск `--dry-run` (показывает промпт, маскирование и BFS-контекст без расхода API):**

```bash
cr check --dry-run
```

**Что показать преподавателю в выводе `--dry-run`:**
1. В `system prompt` — JSON-контракт ответа с обязательным полем **`evidence`** (для двухуровневой пост-валидации).
2. В блоке `## Diff` — токен `sk-proj-...` автоматически заменён на **`<REDACTED_SECRET>`** до отправки в API (ФТ-3).
3. В блоке `## Контекст: связанные файлы (только сигнатуры)` — по графу зависимостей подтянулся **`checkout.py`** (только сигнатура `format_average_bill(prices: list[float]) -> str` и docstring, без тела функции — ФТ-2).

**При наличии ключа / интернета (или локальной Ollama) — живое ревью и форматы отчётов:**

```bash
cr check
cr check --format md
cr check --format sarif --output review.sarif
```

---

### Кейс 2. Межмодульный баг (`None` dereference в Python) + пропущенный `await` в TypeScript

Откатываем `pricing.py` и вносим две ошибки: в `checkout.py` и `cart.ts`.

**1) Что меняем в `checkout.py` (Python):**
- **Было (строки 6–9):**
  ```python
  avg = calc_average_price(prices)
  if avg is None:
      return "0.00 RUB"
  return f"{avg:.2f} RUB"
  ```
- **Стало** (убрали проверку `if avg is None:`, хотя по контракту `pricing.calc_average_price` возвращает `float | None`; умножение `None * 1.2` упадёт с `TypeError`):
  ```python
  avg = calc_average_price(prices)
  return f"{avg * 1.2:.2f} RUB"
  ```

**2) Что меняем в `cart.ts` (TypeScript):**
- **Было (строка 4):** `const items = await fetchCart(cartId);`
- **Стало** (забыли `await`, поэтому `items` имеет тип `Promise<CartItem[]>`, а `items.length` равно `undefined`):
  ```typescript
  const items = fetchCart(cartId);
  ```

**Команда для внесения обеих ошибок:**

```bash
git checkout -- pricing.py

cat <<'EOF' > checkout.py
from pricing import calc_average_price


def format_average_bill(prices: list[float]) -> str:
    """Сформировать строку со средним чеком с учётом налога."""
    avg = calc_average_price(prices)
    return f"{avg * 1.2:.2f} RUB"
EOF

cat <<'EOF' > cart.ts
import { fetchCart } from "./api";

export async function countItems(cartId: string): Promise<number> {
  const items = fetchCart(cartId);
  return items.length;
}
EOF
```

**Проверка:**

```bash
cr check --dry-run
# При наличии ключа / Ollama:
cr check
```

**Что пояснить преподавателю:**
- Для `checkout.py` модель получает сигнатуру `pricing.calc_average_price(...) -> float | None` и видит `None` dereference.
- Для `cart.ts` модель получает сигнатуру `api.fetchCart(cartId: string): Promise<CartItem[]>` и видит забытый `await`.

---

### Кейс 3. Подавление шума (`ignore`), `baseline` и сверка исправлений (`--verify`)

**1) Подавление строкой `# code-reviewer: ignore` в `checkout.py`:**
```bash
cat <<'EOF' > checkout.py
from pricing import calc_average_price


def format_average_bill(prices: list[float]) -> str:
    """Сформировать строку со средним чеком с учётом налога."""
    avg = calc_average_price(prices)
    # code-reviewer: ignore
    return f"{avg * 1.2:.2f} RUB"
EOF

cr check
cr check --no-ignore   # временно показать подавленное замечание
```

**2) Фиксация `baseline` и сверка `--verify`:**
```bash
cat <<'EOF' > checkout.py
from pricing import calc_average_price


def format_average_bill(prices: list[float]) -> str:
    """Сформировать строку со средним чеком с учётом налога."""
    avg = calc_average_price(prices)
    return f"{avg * 1.2:.2f} RUB"
EOF

cr check --save-baseline
cr check --baseline   # показывает только новые замечания поверх baseline

# Возвращаем чистые версии и проверяем, что старое замечание закрыто:
git checkout -- checkout.py cart.ts
cr check --verify
```

---

## Блок 4. Подтверждение 5 правок преподавателя (тесты, качество кода, замер НФТ-2, `doctor`)

Сначала диагностика на демо-репозитории:

```bash
cr doctor
```

Затем переходим в корень проекта `code-reviewer-1-main` для запуска автотестов, статанализа и замера НФТ-2:

```bash
cd /home/gargamel/Downloads/code-reviewer-1-main
export PATH="$HOME/.local/bin:$PATH"

# 1. Тесты по правкам (уровень 2 пост-валидации, корпус 52 секретов, ДИ Уилсона, дефолты конфига)
uv run pytest -v tests/test_findings.py tests/test_secrets.py tests/test_eval.py tests/test_config.py

# 2. Полный прогон 114 тестов, линтер ruff и строгая проверка типов mypy
uv run pytest -q
uv run ruff check src tests scripts
uv run mypy src

# 3. Серийный замер НФТ-2: 500 файлов (Python + JS/TS), 100 инкрементальных прогонов (<= 2.0 с)
uv run python scripts/benchmark_nfr.py --mode index --files 500 --runs 100
```

---

## Блок 5. Очистка временного стенда и навигация по исходникам

Удалить временный репозиторий после показа:

```bash
rm -rf /tmp/demo-app
```

Если преподаватель попросит показать реализацию в исходном коде:
- **Парсеры AST (Tier A/B):** `src/code_reviewer/indexing/parsers/python_ast.py`, `src/code_reviewer/indexing/parsers/treesitter.py`
- **Граф зависимостей и BFS:** `src/code_reviewer/core/models.py` (`RepoMap.related`), `src/code_reviewer/review/context.py`
- **Эвристическое маскирование секретов и корпус:** `src/code_reviewer/review/secrets.py`, `tests/fixtures/secrets_corpus.json`
- **Двухуровневая пост-валидация (`filter_to_paths` + `validate_evidence`):** `src/code_reviewer/review/findings.py`, `src/code_reviewer/review/pipeline.py`
- **Оценка качества (ДИ Уилсона, `dataset_version`):** `src/code_reviewer/workflows/eval.py`
- **Бенчмарк производительности (НФТ-2 / НФТ-3):** `scripts/benchmark_nfr.py`
