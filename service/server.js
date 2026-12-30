import {createServer} from 'node:http'
import handler from './api/library.js'

createServer((req,res) => {
  if (req.url === '/api/library') return handler(req,res)
  res.writeHead(404).end()
}).listen(Number(process.env.PORT || 3100), '127.0.0.1')
