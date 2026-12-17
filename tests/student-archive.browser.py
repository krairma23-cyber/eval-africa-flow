import asyncio, json, base64, time
from urllib.parse import urlparse, parse_qs
from playwright.async_api import async_playwright, expect

async def main():
 async with async_playwright() as pw:
  browser = await pw.chromium.launch(headless=True)
  context = await browser.new_context(viewport={"width":1280,"height":1800}, service_workers='block')
  page = await context.new_page()
  user={'id':'00000000-0000-4000-8000-000000000001','email':'archive-test@example.invalid','aud':'authenticated','role':'authenticated','app_metadata':{},'user_metadata':{}}
  active={'id':'00000000-0000-4000-8000-000000000011','first_name':'Actif','last_name':'Test','student_number':'ACTIVE','archived_at':None}
  archived={**active,'id':'00000000-0000-4000-8000-000000000012','first_name':'Archive','student_number':'ARCHIVED','archived_at':'2026-12-01'}
  requests=[]
  async def mock(route):
   req=route.request; u=urlparse(req.url); q=parse_qs(u.query); table=u.path.split('/')[-1]; data=[]; count=None
   requests.append((table,q))
   if '/auth/v1/' in u.path: data=user
   elif table=='get_current_user_roles': data=[{'role':'admin'}]
   elif table=='profiles': data=[{'user_id':user['id'],'school_id':'school-test','full_name':'Test direction'}]
   elif table=='schools': data=[{'id':'school-test','name':'École test'}]
   elif table=='user_plan_features': data=[{'plan_id':'standard','max_students':300}]
   elif table=='students':
    data=[active] if q.get('archived_at')==['is.null'] else [active,archived]; count=len(data)
   elif table=='classrooms':
    if q.get('select')==['color']: data=[{'color':'#336699'}]
    else:
     filtered=q.get('enrollments.students.archived_at')==['is.null'] and 'students!inner' in q.get('select',[''])[0]
     data=[{'id':'class-test','name':'Classe test','capacity':30,'color':'#336699','grade_levels':{'name':'CM2'},'academic_years':{'name':'2026-2027'},'enrollments':[{'id':'e1'}] if filtered else [{'id':'e1'},{'id':'e2'}],'classroom_subjects':[]}]
   elif table=='enrollments':
    sel=q.get('select',[''])[0]
    filtered=q.get('students.archived_at')==['is.null'] and 'students!inner' in sel
    data=[{'student_id':s['id'],'students':s} for s in ([active] if filtered else [active,archived])]
   elif table=='assessments':
    if 'classroom_subject_id' in q.get('select',[''])[0] and '*' not in q.get('select',[''])[0]:
     data=[{'classroom_subject_id':'subject-test','classroom_subjects':{'classroom_id':'class-test'},'terms':{'end_date':'2027-07-01','grades_closed_at':None}}]
    else: data=[{'id':'assessment-test','title':'Évaluation test','assessment_date':'2026-12-01','max_score':20,'coefficient':1,'assessment_types':{'name':'Examen'},'classroom_subjects':{'subjects':{'name':'Mathématiques'},'classrooms':{'name':'Classe test','color':'#336699'}}}]
   accept=req.headers.get('accept','')
   if 'vnd.pgrst.object' in accept and isinstance(data,list): data=data[0] if data else None
   headers={'Content-Type':'application/json','Access-Control-Allow-Origin':'*','Access-Control-Expose-Headers':'Content-Range'}
   if count is not None: headers['Content-Range']=f'0-{max(0,count-1)}/{count}'
   await route.fulfill(status=200,headers=headers,body='' if req.method=='HEAD' else json.dumps(data))
  await context.route('https://*.supabase.co/**',mock)
  await page.goto('http://localhost:8080/')
  payload=base64.urlsafe_b64encode(json.dumps({'sub':user['id'],'exp':int(time.time())+3600}).encode()).decode().rstrip('=')
  session={'access_token':'e30.'+payload+'.test-only','refresh_token':'test-only','expires_at':int(time.time())+3600,'expires_in':3600,'token_type':'bearer','user':user}
  await page.evaluate('(s)=>localStorage.setItem("sb-xckeensgwzwrweloaeoy-auth-token",JSON.stringify(s))',session)
  try:
   await page.goto('http://localhost:8080/dashboard')
   await expect(page.get_by_role('heading',name='EvalScol IA',exact=True)).to_be_visible()
   await expect(page.get_by_text('Élèves inscrits',exact=True)).to_be_visible()
   student_counts=[q for t,q in requests if t=='students' and q.get('select')==['id']]
   assert student_counts and all(q.get('archived_at')==['is.null'] for q in student_counts), 'Dashboard/plan counters must exclude archives'
   await page.goto('http://localhost:8080/dashboard/classrooms')
   await expect(page.get_by_text('1 / 30',exact=True)).to_be_visible()
   await page.get_by_role('button',name='Élèves',exact=True).click()
   dialog=page.get_by_role('dialog')
   await expect(dialog.get_by_text('Actif Test',exact=True)).to_be_visible()
   await expect(dialog.get_by_text('Archive Test',exact=True)).to_have_count(0)
   await dialog.get_by_role('button',name='Fermer',exact=True).click()
   await page.goto('http://localhost:8080/dashboard/assessments')
   await page.get_by_role('button',name='Saisir les notes',exact=True).click()
   dialog=page.get_by_role('dialog')
   await expect(dialog.get_by_role('spinbutton',name='Note de Actif Test',exact=True)).to_be_visible()
   await expect(dialog.get_by_text('Archive Test',exact=True)).to_have_count(0)
   print('PASS: dashboard and plan active counters; class capacity; class roster; grade-entry roster (simulated network data).')
  except Exception:
   print(await page.locator('body').aria_snapshot()); raise
  finally: await browser.close()
asyncio.run(main())
