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
