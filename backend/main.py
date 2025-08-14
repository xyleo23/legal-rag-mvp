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
