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
