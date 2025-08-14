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
