import test from 'node:test'
import assert from 'node:assert/strict'
import {randomUUID} from 'node:crypto'
import {PGlite} from '@electric-sql/pglite'
import {identity, library} from './library.js'
import {authenticate} from './api/library.js'

test('missing bearer credentials fail closed', async () => {
  await assert.rejects(authenticate(''), {status:401})
})

test('web-compatible PostgreSQL operations', async t => {
  const db = new PGlite()
  t.after(() => db.close())
  await db.exec(`
    CREATE TYPE "LinkStatus" AS ENUM ('SAVED','IN_PROGRESS','FINISHED');
    CREATE TABLE "User" (id text primary key, email text unique, name text, "createdAt" timestamp, "updatedAt" timestamp);
    CREATE TABLE "Account" (id text primary key, "userId" text references "User", type text, provider text, "providerAccountId" text, unique(provider,"providerAccountId"));
    CREATE TABLE "Link" (id text primary key, "userId" text references "User", url text not null, title text, synopsis text, status "LinkStatus", "ownerKey" text not null, "createdAt" timestamp, "updatedAt" timestamp, unique(url,"ownerKey"));
  `)
  const alice = {email:'alice@example.org',email_verified:true,sub:'123'}
  const a = await identity(db,alice)
  const b = await identity(db,{...alice,email:'b@example.org',sub:'456'})
  const id = randomUUID()
  const create = {action:'create',id,url:'https://example.org',createdAt:1710000000}
  await t.test('repeat sign-in uses subject and refuses email-only matches', async () => {
    assert.equal(await identity(db,alice),a)
    await assert.rejects(identity(db,{...alice,sub:'999'}),{status:409})
    await assert.rejects(identity(db,{...alice,email_verified:false}),{status:401})
  })
  await t.test('replay is safe and duplicate URLs are detected',async () => {
    assert.equal((await library(db,a,create)).duplicate,false)
    assert.equal((await library(db,a,create)).duplicate,false)
    assert.equal((await library(db,a,{...create,id:randomUUID()})).duplicate,true)
    assert.equal((await library(db,a)).items.length,1)
    assert.equal((await library(db,a)).items[0].createdAt,create.createdAt)
  })
  await t.test('edits preserve other fields and manual title wins',async () => {
    await library(db,a,{action:'title',id,title:'Edited'})
    await library(db,a,{action:'metadata',id,title:'Auto'})
    await library(db,a,{action:'status',id,status:'IN_PROGRESS'})
    const [row] = (await library(db,a)).items
    assert.equal(row.title,'Edited')
    assert.equal(row.status,'IN_PROGRESS')
    assert.equal(row.ownerKey,undefined)
  })
  await t.test('read, update and delete stay inside one account',async () => {
    assert.deepEqual((await library(db,b)).items,[])
    await library(db,b,{action:'title',id,title:'Overwrite',userId:a})
    await library(db,b,{action:'delete',id})
    assert.equal((await library(db,a)).items[0].title,'Edited')
    await library(db,a,{action:'delete',id})
    assert.deepEqual((await library(db,a)).items,[])
  })
  await t.test('invalid addresses and statuses fail',async () => {
    await assert.rejects(library(db,a,{...create,url:'javascript:bad'}),{status:400})
    await assert.rejects(library(db,a,{action:'status',id,status:'UNKNOWN'}),{status:400})
  })
})
