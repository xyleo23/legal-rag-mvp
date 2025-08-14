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
