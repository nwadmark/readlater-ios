import {OAuth2Client} from 'google-auth-library'
import pg from 'pg'
import {Problem, identity, library} from '../library.js'

const google = new OAuth2Client()
let pool

export async function authenticate(header) {
  const audience = process.env.GOOGLE_IOS_CLIENT_ID
  const match = /^Bearer ([^\s]+)$/.exec(header ?? '')
  if (!match) throw new Problem(401, 'Sign in with Google.')
  if (!audience || !process.env.DATABASE_URL) throw new Problem(503, 'Sync is not configured.')
  try {
    const ticket = await google.verifyIdToken({idToken: match[1], audience})
    const profile = ticket.getPayload()
    if (!profile?.sub || profile.aud !== audience || profile.exp <= Date.now()/1000) throw Error()
    return profile
  } catch {
    throw new Problem(401, 'Please sign in again.')
  }
}

async function readBody(req) {
  if (req.method === 'GET') return undefined
  if (req.method !== 'POST') throw new Problem(405, 'Use GET or POST.')
  if (!req.headers['content-type']?.startsWith('application/json')) throw new Problem(415, 'JSON required.')
  if (req.body && typeof req.body === 'object') return req.body
  const chunks = []
  let bytes = 0
  for await (const chunk of req) {
    bytes += chunk.length
    if (bytes > 32768) throw new Problem(413, 'Change too large.')
    chunks.push(chunk)
  }
  try { return JSON.parse(Buffer.concat(chunks).toString()) }
  catch { throw new Problem(400, 'Invalid JSON.') }
}

export default async function handler(req, res) {
  res.setHeader('Content-Type', 'application/json')
  res.setHeader('Cache-Control', 'private, no-store')
  let db
  try {
    const profile = await authenticate(req.headers.authorization)
    const change = await readBody(req)
    pool ??= new pg.Pool({connectionString: process.env.DATABASE_URL, max: 4, connectionTimeoutMillis: 7000})
    db = await pool.connect()
    await db.query('BEGIN')
    await db.query('SELECT pg_advisory_xact_lock(hashtext($1))', ['google:' + profile.sub])
    const user = await identity(db, profile)
    const result = await library(db, user, change)
    await db.query('COMMIT')
    res.end(JSON.stringify(result))
  } catch (error) {
    if (db) await db.query('ROLLBACK').catch(() => {})
    res.statusCode = error instanceof Problem ? error.status : 503
    res.end(JSON.stringify({error: error instanceof Problem ? error.message : 'Sync unavailable. Try again.'}))
  } finally { db?.release() }
}
