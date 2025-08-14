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
