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
