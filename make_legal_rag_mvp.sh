#!/bin/bash
set -e

# Перейти на рабочий стол или создать папку там
mkdir -p ~/Desktop/legal-rag-mvp
cd ~/Desktop/legal-rag-mvp

# .gitignore
cat > .gitignore <<'EOF'
__pycache__/
*.pyc
node_modules/
venv/
qdrant_data/
.env
.DS_Store
EOF

# .env.example
cat > .env.example <<'EOF'
DEEPSEEK_API_KEY=your_api_key_here
QDRANT_HOST=qdrant
QDRANT_PORT=6333
EOF

# README.md (сокращённый вариант, можешь дополнить)
cat > README.md <<'EOF'
# Legal RAG MVP

Система поиска и анализа юридических документов с RAG и DeepSeek LLM.

...

## Быстрая установка одной командой (VPS с Ubuntu)

1. Подключитесь по SSH к вашему серверу:
ssh user@IP_Сервера

2. Скачайте и запустите скрипт, передав ссылку на свой репозиторий:
wget https://raw.githubusercontent.com/xyleo23/legal-rag-mvp/main/install.sh
chmod +x install.sh
./install.sh https://github.com/xyleo23/legal-rag-mvp.git

3. Укажите при запросе ваш DEEPSEEK_API_KEY.

После выполнения скрипта будут выведены ссылки:
- Frontend — http://<IP>:5173
- Backend API/docs — http://<IP>:8000/docs
- Qdrant UI — http://<IP>:6333/dashboard
EOF

# docker-compose.yml
cat > docker-compose.yml <<'EOF'
version: '3.8'
services:
  qdrant:
    image: qdrant/qdrant:latest
    ports:
      - "6333:6333"
    volumes:
      - ./qdrant_data:/qdrant/storage
  backend:
    build: ./backend
    ports:
      - "8000:8000"
    volumes:
      - ./backend:/app
    depends_on:
      - qdrant
    env_file:
      - .env
  frontend:
    build: ./frontend
    ports:
      - "5173:5173"
    volumes:
      - ./frontend:/app
    depends_on:
      - backend
EOF

# install.sh с github логином xyleo23
cat > install.sh <<'EOF'
#!/bin/bash
set -e

echo "=== Установка Docker и Docker Compose ==="
sudo apt update && sudo apt upgrade -y
sudo apt install -y docker.io docker-compose git
sudo usermod -aG docker $USER

echo "=== Клонирование проекта с GitHub ==="
if [ -z "$1" ]; then
  echo "❌ Укажи ссылку на свой репозиторий. Пример:"
  echo "./install.sh https://github.com/user/legal-rag-mvp.git"
  exit 1
fi

REPO_URL=$1
PROJECT_DIR=$(basename $REPO_URL .git)

if [ -d "$PROJECT_DIR" ]; then
  echo "⚠ Папка $PROJECT_DIR уже существует, пропускаем клонирование."
else
  git clone $REPO_URL
fi

cd $PROJECT_DIR

echo "=== Подготовка .env ==="
if [ ! -f ".env" ]; then
  cp .env.example .env
  echo "❗ Вставьте ваш DEEPSEEK_API_KEY в файл .env"
  read -p "Введите ваш DEEPSEEK_API_KEY: " DEEPSEEK_KEY
  sed -i "s|your_api_key_here|$DEEPSEEK_KEY|" .env
fi

echo "=== Сборка контейнеров ==="
docker-compose build

echo "=== Запуск контейнеров ==="
docker-compose up -d

IP=$(hostname -I | awk '{print $1}')
echo "✅ Установка завершена!"
echo "Frontend:  http://$IP:5173"
echo "Backend API docs: http://$IP:8000/docs"
echo "Qdrant dashboard: http://$IP:6333/dashboard"
EOF
chmod +x install.sh

# backend
mkdir -p backend/services

cat > backend/requirements.txt <<'EOF'
fastapi
uvicorn
python-multipart
pydantic
qdrant-client
sentence-transformers
langchain
python-docx
pymupdf
rank-bm25
requests
EOF

cat > backend/Dockerfile <<'EOF'
FROM python:3.11
WORKDIR /app
COPY requirements.txt ./
RUN pip install --no-cache-dir -r requirements.txt
COPY . .
CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000", "--reload"]
EOF

cat > backend/main.py <<'EOF'
from fastapi import FastAPI, UploadFile, File, Query
from services.document_processor import process_document, get_document_content
from services.search_service import hybrid_search
from services.rag_pipeline import generate_answer

app = FastAPI()

@app.post("/documents/upload")
async def upload_document(file: UploadFile = File(...)):
    return {"status": "ok", "doc_id": process_document(file)}

@app.get("/search")
async def search(q: str = Query(...)):
    return hybrid_search(q)

@app.post("/analyze")
async def analyze(q: str = Query(...)):
    return generate_answer(q)

@app.get("/documents/{doc_id}/content")
async def get_doc_content(doc_id: str):
    return get_document_content(doc_id)
EOF

cat > backend/services/document_processor.py <<'EOF'
import uuid, fitz, docx, os, tempfile
from sentence_transformers import SentenceTransformer
from langchain.text_splitter import RecursiveCharacterTextSplitter
from qdrant_client import QdrantClient
from qdrant_client.http import models

QDRANT_HOST = os.getenv("QDRANT_HOST", "localhost")
QDRANT_PORT = int(os.getenv("QDRANT_PORT", 6333))

qdrant = QdrantClient(QDRANT_HOST, port=QDRANT_PORT)
embedder = SentenceTransformer("BAAI/bge-m3")

COLLECTION_NAME = "legal_docs"
qdrant.recreate_collection(
    collection_name=COLLECTION_NAME,
    vectors_config=models.VectorParams(size=1024, distance=models.Distance.COSINE)
)

def extract_text_from_pdf(path):
    doc = fitz.open(path)
    return [(p+1, page.get_text()) for p, page in enumerate(doc)]

def extract_text_from_docx(path):
    d = docx.Document(path)
    return [(None, "\n".join(p.text for p in d.paragraphs))]

def chunk_text(text):
    splitter = RecursiveCharacterTextSplitter(chunk_size=900, chunk_overlap=175, length_function=len)
    return splitter.split_text(text)

def process_document(file):
    temp_path = tempfile.mktemp()
    with open(temp_path, "wb") as f: f.write(file.file.read())
    chunks_with_pages = []
    if file.filename.lower().endswith(".pdf"):
        for page_num, page_text in extract_text_from_pdf(temp_path):
            for ch in chunk_text(page_text):
                chunks_with_pages.append((page_num, ch))
    elif file.filename.lower().endswith(".docx"):
        for page_num, text in extract_text_from_docx(temp_path):
            for ch in chunk_text(text):
                chunks_with_pages.append((page_num, ch))
    elif file.filename.lower().endswith(".txt"):
        text = open(temp_path, "r", encoding="utf-8").read()
        for ch in chunk_text(text):
            chunks_with_pages.append((None, ch))
    else:
        raise ValueError("Неподдерживаемый формат")

    doc_id = str(uuid.uuid4())
    vectors = embedder.encode([c[1] for c in chunks_with_pages]).tolist()
    payloads = [{
        "doc_id": doc_id,
        "chunk_id": idx,
        "page": page_num or "",
        "content": chunk_text_,
        "filename": file.filename
    } for idx, (page_num, chunk_text_) in enumerate(chunks_with_pages)]
    qdrant.upsert(
        collection_name=COLLECTION_NAME,
        points=models.Batch(
            ids=[uuid.uuid4().hex for _ in chunks_with_pages],
            vectors=vectors,
            payloads=payloads
        )
    )
    return doc_id

def get_document_content(doc_id):
    res = qdrant.scroll(
        collection_name=COLLECTION_NAME,
        scroll_filter=models.Filter(
            must=[models.FieldCondition(key="doc_id", match=models.MatchValue(value=doc_id))]
        ),
        limit=1000
    )
    if not res[0]: return {}
    filename = res[0][0].payload["filename"]
    chunks = [p.payload["content"] for p in res[0]]
    return {"filename": filename, "content": "\n".join(chunks), "highlight": []}
EOF

cat > backend/services/search_service.py <<'EOF'
import os
from qdrant_client import QdrantClient
from sentence_transformers import SentenceTransformer

QDRANT_HOST = os.getenv("QDRANT_HOST", "localhost")
QDRANT_PORT = int(os.getenv("QDRANT_PORT", 6333))

client = QdrantClient(QDRANT_HOST, port=QDRANT_PORT)
embedder = SentenceTransformer("BAAI/bge-m3")
COLLECTION_NAME = "legal_docs"

def hybrid_search(query, top_k=5):
    qv = embedder.encode(query).tolist()
    results = client.search(collection_name=COLLECTION_NAME, query_vector=qv, limit=top_k)
    return [{
        "score": r.score,
        "content": r.payload["content"],
        "filename": r.payload["filename"],
        "doc_id": r.payload["doc_id"],
        "chunk_id": r.payload["chunk_id"],
        "page": r.payload.get("page", ""),
        "link": f"/doc/{r.payload['doc_id']}?highlight={r.payload['chunk_id']}"
    } for r in results]
EOF

cat > backend/services/rag_pipeline.py <<'EOF'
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
EOF

# frontend
mkdir -p frontend/src/pages frontend/src/router

cat > frontend/Dockerfile <<'EOF'
FROM node:18
WORKDIR /app
COPY package*.json ./
RUN npm install
COPY . .
CMD ["npm", "run", "dev", "--", "--host"]
EOF

cat > frontend/package.json <<'EOF'
{
  "name": "legal-rag-frontend",
  "version": "1.0.0",
  "private": true,
  "scripts": {
    "dev": "vite",
    "build": "vite build",
    "preview": "vite preview"
  },
  "dependencies": {
    "axios": "^1.4.0",
    "pinia": "^2.0.33",
    "vue": "^3.3.4",
    "vue-router": "^4.2.2"
  },
  "devDependencies": {
    "@vitejs/plugin-vue": "^4.2.3",
    "vite": "^4.3.9"
  }
}
EOF

cat > frontend/vite.config.js <<'EOF'
import { defineConfig } from 'vite'
import vue from '@vitejs/plugin-vue'

export default defineConfig({
  plugins: [vue()],
  server: {
    host: true,
    port: 5173,
    proxy: {
      '/api': 'http://backend:8000'
    }
  }
})
EOF

cat > frontend/src/App.vue <<'EOF'
<template>
  <router-view/>
</template>
EOF

cat > frontend/src/main.js <<'EOF'
import { createApp } from 'vue'
import { createPinia } from 'pinia'
import App from './App.vue'
import router from './router'

import './style.css'

const app = createApp(App)
app.use(createPinia())
app.use(router)
app.mount('#app')
EOF

cat > frontend/src/router/index.js <<'EOF'
import { createRouter, createWebHistory } from 'vue-router'
import SearchPage from '../pages/SearchPage.vue'
import DocumentPage from '../pages/DocumentPage.vue'
import UploadPage from '../pages/UploadPage.vue'

const routes = [
  { path: '/', component: SearchPage },
  { path: '/doc/:id', component: DocumentPage },
  { path: '/upload', component: UploadPage }
]

export default createRouter({
  history: createWebHistory(),
  routes
})
EOF

cat > frontend/src/pages/SearchPage.vue <<'EOF'
<template>
  <div class="container">
    <h1>Поиск по судебным материалам</h1>
    <input v-model="query" @keyup.enter="doSearch" placeholder="Введите запрос..." />
    <button @click="doSearch">Поиск</button>
    <button v-if="results.length" @click="analyze">AI-анализ</button>

    <div v-if="answer">
      <h2>AI-ответ</h2>
      <p>{{ answer.answer }}</p>
      <h3>Источники:</h3>
      <ul>
        <li v-for="src in answer.sources" :key="src.doc_id+src.chunk_id">
          <router-link :to="src.link">
            {{ src.filename }}<span v-if="src.page"> (стр. {{ src.page }})</span> — «{{ src.content.substring(0, 80) }}...»
          </router-link>
        </li>
      </ul>
    </div>

    <hr />

    <div v-if="results.length">
      <h2>Результаты поиска:</h2>
      <div v-for="res in results" :key="res.doc_id" class="result">
        <p><strong>{{ res.filename }}</strong></p>
        <p>{{ res.content }}</p>
        <small>score: {{ res.score.toFixed(3) }}</small>
      </div>
    </div>
  </div>
</template>

<script>
import axios from 'axios'
export default {
  data() {
    return { query: '', results: [], answer: null }
  },
  methods: {
    async doSearch() {
      try {
        const r = await axios.get('/api/search', { params: { q: this.query } })
        this.results = r.data
        this.answer = null
      } catch (e) {
        alert('Ошибка поиска: ' + e.message)
      }
    },
    async analyze() {
      try {
        const r = await axios.post('/api/analyze', null, { params: { q: this.query } })
        this.answer = r.data
      } catch (e) {
        alert('Ошибка AI-анализа: ' + e.message)
      }
    }
  }
}
</script>

<style>
.container { max-width: 800px; margin: auto; padding: 20px; }
.result { border-bottom: 1px solid #ccc; padding: 10px 0; }
</style>
EOF

cat > frontend/src/pages/UploadPage.vue <<'EOF'
<template>
  <div class="container" @drop.prevent="onDrop" @dragover.prevent>
    <h1>Загрузка документа</h1>
    <div class="dropzone">
      <p v-if="!file">Перетащите файл сюда или выберите</p>
      <p v-else>Выбран: {{ file.name }}</p>
      <input type="file" @change="onFileChange" />
    </div>
    <button :disabled="!file" @click="upload">Загрузить</button>
    <p v-if="status">{{ status }}</p>
  </div>
</template>

<script>
import axios from 'axios'
export default {
  data() {
    return { file: null, status: '' }
  },
  methods: {
    onFileChange(e) { this.file = e.target.files[0] },
    onDrop(e) { this.file = e.dataTransfer.files[0] },
    async upload() {
      if (!this.file) return
      const formData = new FormData()
      formData.append('file', this.file)
      this.status = 'Загрузка...'
      try {
        const res = await axios.post('/api/documents/upload', formData)
        this.status = '✅ Загружено (ID: ' + res.data.doc_id + ')'
      } catch (e) {
        this.status = '❌ Ошибка: ' + e.message
      }
    }
  }
}
</script>

<style>
.container { max-width: 600px; margin: auto; padding: 20px; }
.dropzone { border: 2px dashed #ccc; padding: 20px; margin-bottom: 15px; text-align: center; }
</style>
EOF

cat > frontend/src/pages/DocumentPage.vue <<'EOF'
<template>
  <div class="container">
    <h1>{{ filename }}</h1>
    <div>
      <p v-for="(p,i) in paragraphs"
         :key="i"
         :ref="el => paraRefs[i] = el"
         :class="{highlight: highlightIds.includes(i)}">
        {{ p }}
      </p>
    </div>
  </div>
</template>

<script>
import axios from 'axios'
export default {
  data() {
    return { filename: '', paragraphs: [], highlightIds: [], paraRefs: {} }
  },
  async mounted() {
    const id = this.$route.params.id
    const highlight = this.$route.query.highlight ? [parseInt(this.$route.query.highlight)] : []
    const r = await axios.get(`/api/documents/${id}/content`)
    this.filename = r.data.filename
    this.paragraphs = r.data.content.split('\n').filter(Boolean)
    this.highlightIds = highlight.length ? highlight : (r.data.highlight || [])
    this.$nextTick(() => {
      if (this.highlightIds.length && this.paraRefs[this.highlightIds[0]]) {
        this.paraRefs[this.highlightIds[0]].scrollIntoView({ behavior: 'smooth', block: 'center' })
      }
    })
  }
}
</script>

<style>
.container { max-width: 800px; margin: auto; padding: 20px; }
.highlight { background-color: yellow; }
</style>
EOF

# test_docs (тестовые документы - просто пустые файлы, можно заменить текстом вручную)
mkdir -p test_docs
touch test_docs/case1.pdf
touch test_docs/case2.docx
touch test_docs/case3.txt

echo "✅ Проект legal-rag-mvp создан в ~/Desktop/legal-rag-mvp"
#!/bin/bash
set -e

# Перейти на рабочий стол или создать папку там
mkdir -p ~/Desktop/legal-rag-mvp
cd ~/Desktop/legal-rag-mvp

# .gitignore
cat > .gitignore <<'EOF'
__pycache__/
*.pyc
node_modules/
venv/
qdrant_data/
.env
.DS_Store
EOF

# .env.example
cat > .env.example <<'EOF'
DEEPSEEK_API_KEY=your_api_key_here
QDRANT_HOST=qdrant
QDRANT_PORT=6333
EOF

# README.md (сокращённый вариант, можешь дополнить)
cat > README.md <<'EOF'
# Legal RAG MVP

Система поиска и анализа юридических документов с RAG и DeepSeek LLM.

...

## Быстрая установка одной командой (VPS с Ubuntu)

1. Подключитесь по SSH к вашему серверу:
ssh user@IP_Сервера

2. Скачайте и запустите скрипт, передав ссылку на свой репозиторий:
wget https://raw.githubusercontent.com/xyleo23/legal-rag-mvp/main/install.sh
chmod +x install.sh
./install.sh https://github.com/xyleo23/legal-rag-mvp.git

3. Укажите при запросе ваш DEEPSEEK_API_KEY.

После выполнения скрипта будут выведены ссылки:
- Frontend — http://<IP>:5173
- Backend API/docs — http://<IP>:8000/docs
- Qdrant UI — http://<IP>:6333/dashboard
EOF

# docker-compose.yml
cat > docker-compose.yml <<'EOF'
version: '3.8'
services:
  qdrant:
    image: qdrant/qdrant:latest
    ports:
      - "6333:6333"
    volumes:
      - ./qdrant_data:/qdrant/storage
  backend:
    build: ./backend
    ports:
      - "8000:8000"
    volumes:
      - ./backend:/app
    depends_on:
      - qdrant
    env_file:
      - .env
  frontend:
    build: ./frontend
    ports:
      - "5173:5173"
    volumes:
      - ./frontend:/app
    depends_on:
      - backend
EOF

# install.sh с github логином xyleo23
cat > install.sh <<'EOF'
#!/bin/bash
set -e

echo "=== Установка Docker и Docker Compose ==="
sudo apt update && sudo apt upgrade -y
sudo apt install -y docker.io docker-compose git
sudo usermod -aG docker $USER

echo "=== Клонирование проекта с GitHub ==="
if [ -z "$1" ]; then
  echo "❌ Укажи ссылку на свой репозиторий. Пример:"
  echo "./install.sh https://github.com/user/legal-rag-mvp.git"
  exit 1
fi

REPO_URL=$1
PROJECT_DIR=$(basename $REPO_URL .git)

if [ -d "$PROJECT_DIR" ]; then
  echo "⚠ Папка $PROJECT_DIR уже существует, пропускаем клонирование."
else
  git clone $REPO_URL
fi

cd $PROJECT_DIR

echo "=== Подготовка .env ==="
if [ ! -f ".env" ]; then
  cp .env.example .env
  echo "❗ Вставьте ваш DEEPSEEK_API_KEY в файл .env"
  read -p "Введите ваш DEEPSEEK_API_KEY: " DEEPSEEK_KEY
  sed -i "s|your_api_key_here|$DEEPSEEK_KEY|" .env
fi

echo "=== Сборка контейнеров ==="
docker-compose build

echo "=== Запуск контейнеров ==="
docker-compose up -d

IP=$(hostname -I | awk '{print $1}')
echo "✅ Установка завершена!"
echo "Frontend:  http://$IP:5173"
echo "Backend API docs: http://$IP:8000/docs"
echo "Qdrant dashboard: http://$IP:6333/dashboard"
EOF
chmod +x install.sh

# backend
mkdir -p backend/services

cat > backend/requirements.txt <<'EOF'
fastapi
uvicorn
python-multipart
pydantic
qdrant-client
sentence-transformers
langchain
python-docx
pymupdf
rank-bm25
requests
EOF

cat > backend/Dockerfile <<'EOF'
FROM python:3.11
WORKDIR /app
COPY requirements.txt ./
RUN pip install --no-cache-dir -r requirements.txt
COPY . .
CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000", "--reload"]
EOF

cat > backend/main.py <<'EOF'
from fastapi import FastAPI, UploadFile, File, Query
from services.document_processor import process_document, get_document_content
from services.search_service import hybrid_search
from services.rag_pipeline import generate_answer

app = FastAPI()

@app.post("/documents/upload")
async def upload_document(file: UploadFile = File(...)):
    return {"status": "ok", "doc_id": process_document(file)}

@app.get("/search")
async def search(q: str = Query(...)):
    return hybrid_search(q)

@app.post("/analyze")
async def analyze(q: str = Query(...)):
    return generate_answer(q)

@app.get("/documents/{doc_id}/content")
async def get_doc_content(doc_id: str):
    return get_document_content(doc_id)
EOF

cat > backend/services/document_processor.py <<'EOF'
import uuid, fitz, docx, os, tempfile
from sentence_transformers import SentenceTransformer
from langchain.text_splitter import RecursiveCharacterTextSplitter
from qdrant_client import QdrantClient
from qdrant_client.http import models

QDRANT_HOST = os.getenv("QDRANT_HOST", "localhost")
QDRANT_PORT = int(os.getenv("QDRANT_PORT", 6333))

qdrant = QdrantClient(QDRANT_HOST, port=QDRANT_PORT)
embedder = SentenceTransformer("BAAI/bge-m3")

COLLECTION_NAME = "legal_docs"
qdrant.recreate_collection(
    collection_name=COLLECTION_NAME,
    vectors_config=models.VectorParams(size=1024, distance=models.Distance.COSINE)
)

def extract_text_from_pdf(path):
    doc = fitz.open(path)
    return [(p+1, page.get_text()) for p, page in enumerate(doc)]

def extract_text_from_docx(path):
    d = docx.Document(path)
    return [(None, "\n".join(p.text for p in d.paragraphs))]

def chunk_text(text):
    splitter = RecursiveCharacterTextSplitter(chunk_size=900, chunk_overlap=175, length_function=len)
    return splitter.split_text(text)

def process_document(file):
    temp_path = tempfile.mktemp()
    with open(temp_path, "wb") as f: f.write(file.file.read())
    chunks_with_pages = []
    if file.filename.lower().endswith(".pdf"):
        for page_num, page_text in extract_text_from_pdf(temp_path):
            for ch in chunk_text(page_text):
                chunks_with_pages.append((page_num, ch))
    elif file.filename.lower().endswith(".docx"):
        for page_num, text in extract_text_from_docx(temp_path):
            for ch in chunk_text(text):
                chunks_with_pages.append((page_num, ch))
    elif file.filename.lower().endswith(".txt"):
        text = open(temp_path, "r", encoding="utf-8").read()
        for ch in chunk_text(text):
            chunks_with_pages.append((None, ch))
    else:
        raise ValueError("Неподдерживаемый формат")

    doc_id = str(uuid.uuid4())
    vectors = embedder.encode([c[1] for c in chunks_with_pages]).tolist()
    payloads = [{
        "doc_id": doc_id,
        "chunk_id": idx,
        "page": page_num or "",
        "content": chunk_text_,
        "filename": file.filename
    } for idx, (page_num, chunk_text_) in enumerate(chunks_with_pages)]
    qdrant.upsert(
        collection_name=COLLECTION_NAME,
        points=models.Batch(
            ids=[uuid.uuid4().hex for _ in chunks_with_pages],
            vectors=vectors,
            payloads=payloads
        )
    )
    return doc_id

def get_document_content(doc_id):
    res = qdrant.scroll(
        collection_name=COLLECTION_NAME,
        scroll_filter=models.Filter(
            must=[models.FieldCondition(key="doc_id", match=models.MatchValue(value=doc_id))]
        ),
        limit=1000
    )
    if not res[0]: return {}
    filename = res[0][0].payload["filename"]
    chunks = [p.payload["content"] for p in res[0]]
    return {"filename": filename, "content": "\n".join(chunks), "highlight": []}
EOF

cat > backend/services/search_service.py <<'EOF'
import os
from qdrant_client import QdrantClient
from sentence_transformers import SentenceTransformer

QDRANT_HOST = os.getenv("QDRANT_HOST", "localhost")
QDRANT_PORT = int(os.getenv("QDRANT_PORT", 6333))

client = QdrantClient(QDRANT_HOST, port=QDRANT_PORT)
embedder = SentenceTransformer("BAAI/bge-m3")
COLLECTION_NAME = "legal_docs"

def hybrid_search(query, top_k=5):
    qv = embedder.encode(query).tolist()
    results = client.search(collection_name=COLLECTION_NAME, query_vector=qv, limit=top_k)
    return [{
        "score": r.score,
        "content": r.payload["content"],
        "filename": r.payload["filename"],
        "doc_id": r.payload["doc_id"],
        "chunk_id": r.payload["chunk_id"],
        "page": r.payload.get("page", ""),
        "link": f"/doc/{r.payload['doc_id']}?highlight={r.payload['chunk_id']}"
    } for r in results]
EOF

cat > backend/services/rag_pipeline.py <<'EOF'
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
EOF

# frontend
mkdir -p frontend/src/pages frontend/src/router

cat > frontend/Dockerfile <<'EOF'
FROM node:18
WORKDIR /app
COPY package*.json ./
RUN npm install
COPY . .
CMD ["npm", "run", "dev", "--", "--host"]
EOF

cat > frontend/package.json <<'EOF'
{
  "name": "legal-rag-frontend",
  "version": "1.0.0",
  "private": true,
  "scripts": {
    "dev": "vite",
    "build": "vite build",
    "preview": "vite preview"
  },
  "dependencies": {
    "axios": "^1.4.0",
    "pinia": "^2.0.33",
    "vue": "^3.3.4",
    "vue-router": "^4.2.2"
  },
  "devDependencies": {
    "@vitejs/plugin-vue": "^4.2.3",
    "vite": "^4.3.9"
  }
}
EOF

cat > frontend/vite.config.js <<'EOF'
import { defineConfig } from 'vite'
import vue from '@vitejs/plugin-vue'

export default defineConfig({
  plugins: [vue()],
  server: {
    host: true,
    port: 5173,
    proxy: {
      '/api': 'http://backend:8000'
    }
  }
})
EOF

cat > frontend/src/App.vue <<'EOF'
<template>
  <router-view/>
</template>
EOF

cat > frontend/src/main.js <<'EOF'
import { createApp } from 'vue'
import { createPinia } from 'pinia'
import App from './App.vue'
import router from './router'

import './style.css'

const app = createApp(App)
app.use(createPinia())
app.use(router)
app.mount('#app')
EOF

cat > frontend/src/router/index.js <<'EOF'
import { createRouter, createWebHistory } from 'vue-router'
import SearchPage from '../pages/SearchPage.vue'
import DocumentPage from '../pages/DocumentPage.vue'
import UploadPage from '../pages/UploadPage.vue'

const routes = [
  { path: '/', component: SearchPage },
  { path: '/doc/:id', component: DocumentPage },
  { path: '/upload', component: UploadPage }
]

export default createRouter({
  history: createWebHistory(),
  routes
})
EOF

cat > frontend/src/pages/SearchPage.vue <<'EOF'
<template>
  <div class="container">
    <h1>Поиск по судебным материалам</h1>
    <input v-model="query" @keyup.enter="doSearch" placeholder="Введите запрос..." />
    <button @click="doSearch">Поиск</button>
    <button v-if="results.length" @click="analyze">AI-анализ</button>

    <div v-if="answer">
      <h2>AI-ответ</h2>
      <p>{{ answer.answer }}</p>
      <h3>Источники:</h3>
      <ul>
        <li v-for="src in answer.sources" :key="src.doc_id+src.chunk_id">
          <router-link :to="src.link">
            {{ src.filename }}<span v-if="src.page"> (стр. {{ src.page }})</span> — «{{ src.content.substring(0, 80) }}...»
          </router-link>
        </li>
      </ul>
    </div>

    <hr />

    <div v-if="results.length">
      <h2>Результаты поиска:</h2>
      <div v-for="res in results" :key="res.doc_id" class="result">
        <p><strong>{{ res.filename }}</strong></p>
        <p>{{ res.content }}</p>
        <small>score: {{ res.score.toFixed(3) }}</small>
      </div>
    </div>
  </div>
</template>

<script>
import axios from 'axios'
export default {
  data() {
    return { query: '', results: [], answer: null }
  },
  methods: {
    async doSearch() {
      try {
        const r = await axios.get('/api/search', { params: { q: this.query } })
        this.results = r.data
        this.answer = null
      } catch (e) {
        alert('Ошибка поиска: ' + e.message)
      }
    },
    async analyze() {
      try {
        const r = await axios.post('/api/analyze', null, { params: { q: this.query } })
        this.answer = r.data
      } catch (e) {
        alert('Ошибка AI-анализа: ' + e.message)
      }
    }
  }
}
</script>

<style>
.container { max-width: 800px; margin: auto; padding: 20px; }
.result { border-bottom: 1px solid #ccc; padding: 10px 0; }
</style>
EOF

cat > frontend/src/pages/UploadPage.vue <<'EOF'
<template>
  <div class="container" @drop.prevent="onDrop" @dragover.prevent>
    <h1>Загрузка документа</h1>
    <div class="dropzone">
      <p v-if="!file">Перетащите файл сюда или выберите</p>
      <p v-else>Выбран: {{ file.name }}</p>
      <input type="file" @change="onFileChange" />
    </div>
    <button :disabled="!file" @click="upload">Загрузить</button>
    <p v-if="status">{{ status }}</p>
  </div>
</template>

<script>
import axios from 'axios'
export default {
  data() {
    return { file: null, status: '' }
  },
  methods: {
    onFileChange(e) { this.file = e.target.files[0] },
    onDrop(e) { this.file = e.dataTransfer.files[0] },
    async upload() {
      if (!this.file) return
      const formData = new FormData()
      formData.append('file', this.file)
      this.status = 'Загрузка...'
      try {
        const res = await axios.post('/api/documents/upload', formData)
        this.status = '✅ Загружено (ID: ' + res.data.doc_id + ')'
      } catch (e) {
        this.status = '❌ Ошибка: ' + e.message
      }
    }
  }
}
</script>

<style>
.container { max-width: 600px; margin: auto; padding: 20px; }
.dropzone { border: 2px dashed #ccc; padding: 20px; margin-bottom: 15px; text-align: center; }
</style>
EOF

cat > frontend/src/pages/DocumentPage.vue <<'EOF'
<template>
  <div class="container">
    <h1>{{ filename }}</h1>
    <div>
      <p v-for="(p,i) in paragraphs"
         :key="i"
         :ref="el => paraRefs[i] = el"
         :class="{highlight: highlightIds.includes(i)}">
        {{ p }}
      </p>
    </div>
  </div>
</template>

<script>
import axios from 'axios'
export default {
  data() {
    return { filename: '', paragraphs: [], highlightIds: [], paraRefs: {} }
  },
  async mounted() {
    const id = this.$route.params.id
    const highlight = this.$route.query.highlight ? [parseInt(this.$route.query.highlight)] : []
    const r = await axios.get(`/api/documents/${id}/content`)
    this.filename = r.data.filename
    this.paragraphs = r.data.content.split('\n').filter(Boolean)
    this.highlightIds = highlight.length ? highlight : (r.data.highlight || [])
    this.$nextTick(() => {
      if (this.highlightIds.length && this.paraRefs[this.highlightIds[0]]) {
        this.paraRefs[this.highlightIds[0]].scrollIntoView({ behavior: 'smooth', block: 'center' })
      }
    })
  }
}
</script>

<style>
.container { max-width: 800px; margin: auto; padding: 20px; }
.highlight { background-color: yellow; }
</style>
EOF

# test_docs (тестовые документы - просто пустые файлы, можно заменить текстом вручную)
mkdir -p test_docs
touch test_docs/case1.pdf
touch test_docs/case2.docx
touch test_docs/case3.txt

echo "✅ Проект legal-rag-mvp создан в ~/Desktop/legal-rag-mvp"

