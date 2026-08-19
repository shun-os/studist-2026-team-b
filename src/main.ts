import { createApp } from 'vue'

import App from './App.vue'
import router from './router'
import './assets/teachme-biz.css'

// Vuetify
import 'vuetify/styles'
import { createVuetify } from 'vuetify'
import * as components from 'vuetify/components'
import * as directives from 'vuetify/directives'

// MDI Icons
import '@mdi/font/css/materialdesignicons.css'

const vuetify = createVuetify({
  components,
  directives,
  icons: {
    defaultSet: 'mdi',
  },
  theme: {
    defaultTheme: 'teachmeBiz',
    themes: {
      teachmeBiz: {
        colors: {
          primary: '#2f6fed',
          secondary: '#1c2541',
          success: '#3cb371',
          background: '#f5f6f8',
          surface: '#ffffff',
        },
      },
    },
  },
})

const app = createApp(App)

app.use(router)
app.use(vuetify)

app.mount('#app')
