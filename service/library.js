import { randomUUID } from 'node:crypto'

export class Problem extends Error {
  constructor(status, message) {
    super(message)
    this.status = status
  }
}

export async function identity(db, profile) {
  const {sub, email, email_verified, name} = profile
  if (!sub || !email || email_verified !== true) throw new Problem(401, 'Verify your Google account.')
  const found = await db.query(
    'SELECT "userId" FROM "Account" WHERE provider=$1 AND "providerAccountId"=$2',
    ['google', sub])
  if (found.rows.length) return found.rows[0].userId

  // Never bind an unrecognized subject to an existing account by email.
  const id = randomUUID()
  const user = await db.query(
    'INSERT INTO "User" (id,email,name,"createdAt","updatedAt") VALUES ($1,$2,$3,now(),now()) ON CONFLICT (email) DO NOTHING RETURNING id',
    [id, email, name ?? null])
  if (!user.rows.length) throw new Problem(409, 'Sign in on the website with the original Google account first.')
  await db.query(
    'INSERT INTO "Account" (id,"userId",type,provider,"providerAccountId") VALUES ($1,$2,$3,$4,$5)',
    [randomUUID(), id, 'oauth', 'google', sub])
  return id
}

const columns = 'id,url,title,status,synopsis,EXTRACT(EPOCH FROM "createdAt")::float8 AS "createdAt"'
const bad = () => { throw new Problem(400, 'Invalid link or change.') }

export async function library(db, user, change) {
  if (change === undefined) {
    const result = await db.query('SELECT ' + columns + ' FROM "Link" WHERE "userId"=$1 ORDER BY "createdAt" DESC, id', [user])
    return {items: result.rows}
  }
  if (!change || typeof change !== 'object') bad()
  const {action,id,url,status,title,createdAt} = change
  if (typeof id !== 'string' || !id.length || id.length > 128) bad()
  if (title != null && (typeof title !== 'string' || title.length > 1000 || title.includes('\0'))) bad()
  const label = title?.trim() || null
  const params = [user,id]
  switch (action) {
    case 'create': {
      if (!/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(id)) bad()
      if (typeof url !== 'string' || Buffer.byteLength(url) > 8192 || /\s/.test(url) || !URL.canParse(url)) bad()
      const address = new URL(url)
      if (!['https:', 'http:'].includes(address.protocol) || address.username || address.password) bad()
      if (!Number.isFinite(createdAt) || createdAt < 0) bad()
      const previous = await db.query('SELECT id FROM "Link" WHERE "userId"=$1 AND (id=$2 OR url=$3) ORDER BY (id=$2) DESC LIMIT 1', [...params,url])
      if (previous.rows.length) return {duplicate: previous.rows[0].id !== id}
      await db.query(
        'INSERT INTO "Link" ("userId",id,url,title,"ownerKey",status,"createdAt","updatedAt") VALUES ($1,$2,$3,$4,$5,$6,to_timestamp($7),now())',
        [...params, url, label, 'ios:' + user, 'SAVED', Math.min(createdAt, Date.now()/1000)])
      break
    }
    case 'title':
    case 'metadata':
      await db.query('UPDATE "Link" SET title=$3,"updatedAt"=now() WHERE "userId"=$1 AND id=$2' +
        (action === 'metadata' ? ' AND title IS NULL' : ''), [...params,label])
      break
    case 'status':
      if (!['SAVED','IN_PROGRESS','FINISHED'].includes(status)) bad()
      await db.query('UPDATE "Link" SET status=$3,"updatedAt"=now() WHERE "userId"=$1 AND id=$2', [...params,status])
      break
    case 'delete':
      await db.query('DELETE FROM "Link" WHERE "userId"=$1 AND id=$2', params)
      break
    default: bad()
  }
  return {duplicate: false}
}
