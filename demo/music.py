import math,random,array
from math import sin,exp,tau
random.seed(22)
R=32000
buf=array.array('f',[0])*(42*R)
def note(at,m,v,d,k=0):
 f=440*2**((m-69)/12)*tau
 for i in range(min(int(R*d),len(buf)-int(at*R))):
  t=i/R
  if k==1:a=sin(t*315+10*(1-exp(-40*t)))
  elif k==2:a=random.uniform(-1,1)*.8+sin(t*f)*.2
  else:a=(sin(t*f)+.21*sin(t*f*2.002)+.11*sin(t*f*3.001))*min(1,t*160)
  buf[int(at*R)+i]+=v*a*exp(-5*t/d)
for b in range(17):
 t=b*2.5
 root,*ch=[(38,53,60,64,69),(34,53,57,60,65),(41,52,57,60,67),(36,52,55,62,64)][b%4]
 for j,m in enumerate(ch):note(t+.027*j,m,.105,3.8)
 note(t,root,.19,2)
 if b==16:break
 note(t+1.54,root+7,.14,1)
 for j in range(4):
  s=t+.625*j
  if j%2==0:note(s,40,.16,.37,1)
  elif b:note(s,80,.063,.17,2)
  note(s+.34,97,.039,.096,2)
 for j in range(3):note(t+[.65,1.22,1.92][j],ch[(j+b)%4]+12,.066,1.2)
for t in (27,34):
 for dt,v in [(0,.46),(.042,.23),(.125,.33)]:
  note(t+dt,100,v,.072,2);note(t+dt,76,v*.38,.055)
for t in (5,6,11.6,17,22):note(t,89,.093,.092)
array.array('h',(int(min(1,(len(buf)-i)/R/1.6)*max(-1,min(1,a))*31000) for i,a in enumerate(buf))).tofile(open('track.raw','wb'))
