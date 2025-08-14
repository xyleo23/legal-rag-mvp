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
