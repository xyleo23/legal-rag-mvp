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
