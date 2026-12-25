import crypto from 'node:crypto';

export const sha = value => crypto.createHash('sha256').update(value).digest();
export const equal = (a, b) => { const x=sha(a), y=sha(b); return crypto.timingSafeEqual(x,y); };
export const escapeHtml = s => String(s ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const companies = ['Marlow Law','Kauri Accounting','Harbour Legal','Bridge Physio','Mason & Lee','Northlight Studio'].map((name,i)=>({id:`company-${i+1}`,name,where:`Suite ${i+1}`}));
export function createSystem({now=()=>Date.now(), random=crypto.randomBytes}={}) {
  const settings={building_name:'Harbour House',time_zone:'Pacific/Auckland',hours:[{day:'mon',from:'08:00',to:'17:00'},{day:'tue',from:'08:00',to:'17:00'},{day:'wed',from:'08:00',to:'17:00'},{day:'thu',from:'08:00',to:'17:00'},{day:'fri',from:'08:00',to:'17:00'}],notice:'Welcome to Harbour House',companies,ask:{enabled:true,phone:'optional',email:'optional',message:'optional'},wait_seconds:45};
  const codes=new Map(), keys=new Map(), rings=new Map(), details=new Map(), attempts=new Map();
  const token=()=>random(32).toString('hex');
  function auth(req){const raw=(req.headers.authorization||'').replace(/^Bearer /,''); return [...keys].some(([h,v])=>v.active&&equal(h,sha(raw).toString('hex')));}
  function handle(method,path,body={},headers={}) {
    if(path==='/connect'&&method==='POST') {const ip=headers['x-forwarded-for']||'local', a=attempts.get(ip)||[]; const recent=a.filter(t=>now()-t<60000); if(recent.length>=5)return [429,{code:'too_many',message:'Too many tries'}]; recent.push(now());attempts.set(ip,recent);const code=String(crypto.randomInt(0,1000000)).padStart(6,'0'), claim=token();codes.set(sha(claim).toString('hex'),{code,expires:now()+600000,used:false,approved:false});return [201,{code,claim_token:claim,expires_in:600,interval_seconds:2}]; }
    if(path==='/connect/claim'&&method==='POST'){const c=codes.get(sha(body.claim_token||'').toString('hex'));if(!c||c.used||now()>c.expires)return [410,{}];if(!c.approved)return [202,{}];c.used=true;const key=token();keys.set(sha(key).toString('hex'),{active:true});return [200,{device_key:key,door_name:'Harbour House'}];}
    if(path==='/'&&method==='POST'){if(!headers.origin)return [403,{}];const [action,...args]=String(body.action||'').split(':');if(action==='approve'){for(const c of codes.values())if(c.code===args[0]&&now()<=c.expires)c.approved=true;} else if(action==='off'){for(const [h,k] of keys)k.active=false;}else if(action==='answer'){const r=rings.get(args[0]);if(r)r.state=args[1]==='coming'?'coming':'cannot_come';} else if(action==='notice')settings.notice=String(body.value||'').slice(0,200);else if(action==='hours')settings.hours=JSON.parse(body.value||'[]');return [303,{location:'/'}];}
    if(!auth({headers}))return [401,{code:'switched_off',message:'This iPad is switched off'}];
    if(path==='/settings'&&method==='GET')return headers['if-none-match']==='"1"'?[304,{}]:[200,settings,{etag:'"1"'}];
    if(path==='/health'&&method==='PUT')return [204,{}];
    let m=path.match(/^\/rings\/([^/]+)$/); if(m&&method==='PUT'){if(!companies.some(c=>c.id===body.company_id))return [404,{}];if(!['rang','failed','none'].includes(body.bell)||!body.rang_at)return [422,{code:'invalid',message:'Invalid ring'}];if(!rings.has(m[1]))rings.set(m[1],{...body,state:'waiting'});return [200,{state:rings.get(m[1]).state}];} if(m&&method==='GET')return rings.has(m[1])?[200,{state:rings.get(m[1]).state}]:[404,{}];
    m=path.match(/^\/details\/([^/]+)$/);if(m&&method==='PUT'){if(!companies.some(c=>c.id===body.company_id))return [404,{}];if(!body.name||!body.left_at)return [422,{code:'invalid',message:'Invalid details'}];if(!details.has(m[1]))details.set(m[1],body);return [204,{}];}
    return [404,{}];
  }
  function approve(code){for(const c of codes.values())if(c.code===code)c.approved=true;}
  return {handle,approve,settings,rings,details,keys};
}
export function page(system){const rows=[...system.rings].map(([id,r])=>`<li>${escapeHtml(r.company_id)}: ${escapeHtml(r.state)} <form method="post"><input type="hidden" name="action" value="answer:${escapeHtml(id)}:coming"><button>On my way</button></form><form method="post"><input type="hidden" name="action" value="answer:${escapeHtml(id)}:no"><button>Can't come now</button></form></li>`).join('');return `<!doctype html><meta charset="utf-8"><title>Harbour House</title><h1>Harbour House</h1><form method="post"><input name="code" inputmode="numeric" placeholder="iPad code"><button name="action" value="approve">Approve</button></form><ul>${rows}</ul><form method="post"><input name="value" value="${escapeHtml(system.settings.notice)}"><button name="action" value="notice">Change notice</button></form><form method="post"><button name="action" value="off">Switch iPad off</button></form>`;}
