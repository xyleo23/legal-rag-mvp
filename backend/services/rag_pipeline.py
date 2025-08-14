import os, requests
from .search_service import hybrid_search

DEEPSEEK_API_KEY = os.getenv("DEEPSEEK_API_KEY")
DEEPSEEK_URL = "https://api.deepseek.com/v1/chat/completions"

def generate_answer(query):
    chunks = hybrid_search(query, top_k=5)
    ctx = "\n\n".join(
        [f"[{c['filename']}{' стр.'+str(c['page']) if c['page'] else ''}] {c['content']}" for c in chunks]
    )
    prompt = f"""
Ты — эксперт по праву. Анализируй только следующий контекст:

{ctx}

Вопрос: {query}

- Используй только данные из контекста
- Указывай источник [Файл, стр. X]
- Если данных недостаточно — так и скажи
"""
    resp = requests.post(DEEPSEEK_URL,
        headers={"Authorization": f"Bearer {DEEPSEEK_API_KEY}", "Content-Type": "application/json"},
        json={"model": "deepseek-chat", "messages":[
            {"role": "system", "content": "Ты — юридический эксперт."},
            {"role": "user", "content": prompt}
        ], "temperature": 0.2}
    )
    if resp.status_code != 200:
        return {"error": resp.text}
    answer = resp.json()["choices"][0]["message"]["content"]
    return {"answer": answer, "sources": chunks}
