#import <Cocoa/Cocoa.h>
#import <CoreImage/CoreImage.h>
#define W 0xf6f2e7
#define K 0x11151a
#define A 0xffb351
#define G 0xa8b3c1
#define D 0x252a32
CGContextRef c; int bw,black;
NSColor *col(int h){double r=(h>>16)/255.,g=((h>>8)&255)/255.,b=(h&255)/255.;if(bw)r=g=b=fmax(0,fmin(1,(r*.3+g*.6+b*.1)*1.24-.13));return [NSColor colorWithSRGBRed:r green:g blue:b alpha:1];}
void box(double x,double y,double w,double h,int a,double r){[col(a) setFill];[[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x,y,w,h) xRadius:r yRadius:r]fill];}
void dot(double x,double y,double r,int a){[col(a)setFill];CGContextFillEllipseInRect(c,CGRectMake(x-r,y-r,2*r,2*r));}
void ln(double x,double y,double u,double v,double w,int a){[col(a)setStroke];CGContextSetLineWidth(c,w);CGContextMoveToPoint(c,x,y);CGContextAddLineToPoint(c,u,v);CGContextStrokePath(c);}
void txt(NSString*s,double x,double y,double z,int a){[s drawAtPoint:NSMakePoint(x,y) withAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:z weight:z>=30?NSFontWeightBold:NSFontWeightMedium],NSForegroundColorAttributeName:col(a)}];}
void push(double x,double y,double s){CGContextSaveGState(c);CGContextTranslateCTM(c,x,y);CGContextScaleCTM(c,s,s);}
void pop(){CGContextRestoreGState(c);}
void clip(double x,double y,double w,double h){CGContextClipToRect(c,CGRectMake(x,y,w,h));}
double ease(double t){t=fmin(1,fmax(0,t));return t*t*(3-2*t);}
void scene(double t,int n){
box(-100,-100,1500,1000,0x88b6b9,0);dot(840,156,84,0xffedb5);
for(int i=-1;i<12;i++){int y=255+38*sin(i*8);box(i*128,y,130,240,i%2?0xd89a69:0xf6cf96,0);for(int j=0;j<3;j++)box(i*128+14+j*39,y+18,18,44,0x494848,0);}
dot(660,235,83,0x427a78);box(580,235,160,197,0xe9aa72,0);box(651,118,18,46,0x354549,0);
for(int i=0;i<5;i++)box(588+i*32,248,14,54,0x614642,6);
box(-100,418,1500,390,0xe5bd8c,0);for(int i=0;i<9;i++)ln(-100,425+5*i*i,1400,425+5*i*i,2,0xbc8b68);
for(int i=-4;i<=4;i++)ln(640+i*92,418,640+i*381,810,2,0xbc8b68);
push(-t*14,0,1);
for(int i=-1;i<5;i++){int x=i*368-65;box(x,-70,366,537,i%2?0xba6446:0xe79559,0);box(x+14,-10,339,180,0xf7bd76,0);
for(int j=0;j<3;j++){int u=x+40+j*104;box(u,-34,61,143,0x255053,0);for(int k=0;k<8;k++)ln(u,9+k*10,u+60,9+k*10,3,0x396665);}
box(x+6,108,352,17,0x532e2b,0);for(int j=0;j<23;j++)ln(x+12+j*15,60,x+12+j*15,110,3,K);ln(x+6,58,x+352,58,5,K);
dot(x+184,330,160,0xffce8a);box(x+24,330,320,165,0xffce8a,0);dot(x+184,330,136,0x98705b);box(x+48,330,272,165,0x98705b,0);box(x,482,368,15,0x724436,0);
}
pop();
for(int i=0;i<4;i++){double x=555+i*42+t*21,y=204-i*21+8*sin(i+t*2);ln(x-14,y-7*sin(t*6+i),x,y,3,K);ln(x,y,x+14,y-7*sin(t*6+i),3,K);}
box(-100,499,1500,47,0xad7559,0);
double x=640+(t-3)*(n?-121:113),p=t*6;
push(x,530,1.15);if(n)CGContextScaleCTM(c,-1,1);
ln(-165,4,43,4,8,0x865947);
if(n){for(int i=-1;i<2;i+=2){int u=i*58;dot(u,-40,40,K);dot(u,-40,35,0xd3a478);for(int j=0;j<8;j++)ln(u,-40,u+35*cos(j*.785+t*3),-40+35*sin(j*.785+t*3),1,K);ln(u,-40,-10,-47,5,K);ln(u,-40,i*29,-92,5,K);}ln(-29,-92,28,-92,5,K);ln(28,-92,52,-114,5,K);ln(-30,-92,10,-70,16,K);ln(10,-70,9+16*cos(p),-47+16*sin(p),12,K);ln(-30,-93,-5,-158,38,0x215b66);ln(-5,-158,49,-111,13,K);dot(8,-187,21,K);box(-13,-202,53,8,K,4);}
else{for(int j=-1;j<2;j+=2){ln(0,-95,11+j*17*sin(p),-52,16,K);ln(11+j*17*sin(p),-52,j*35*sin(p),-5-9*fmax(0,j*cos(p)),13,K);}box(-24,-168,49,86,0x142427,17);dot(0,-185,20,K);box(-35,-201,73,6,K,3);box(-20,-218,40,22,K,6);ln(0,-152,-30*sin(p),-89,12,0x111920);box(-36-30*sin(p),-100,40,43,0xb84729,6);}
pop();
for(int i=0;i<3;i++){double u=i*840-424-t*36;box(u,-60,118,673,0x18272c,0);box(u-15,565,148,62,0x162127,0);box(u-12,0,142,53,K,0);ln(u+60,625,u-500,753,90,0x634641);}
}
void photo(int n){bw=1;push(-185,-121,1.29);scene(3,n);pop();bw=0;}
void camera(double t,int n){push(640+9*sin(t*4),805-186*ease((t-1.1)/1.4)+6*sin(5*t),1);
for(int i=-1;i<2;i+=2){ln(i*345,310,i*193,80,138,0xa45639);dot(i*197,80,71,0xce8156);}
box(-201,-28,402,245,K,18);box(-201,-26,402,48,0x363b3e,12);box(-147,-49,92,27,K,5);box(81,-48,66,23,K,6);txt(@"X100VI",-57,-19,18,W);
push(-164,36,.208);clip(0,0,1280,720);scene(t,n);box(591,311,98,3,W,0);box(640,265,3,98,W,0);pop();if(black)box(-164,36,266,150,0x000000,0);dot(149,72,17,G);dot(149,72,13,K);dot(148,130,9,G);pop();}
void card(int n){box(-500,-303,1000,606,0xfdf9f2,3);push(-486,-289,.759375);clip(0,0,1280,720);photo(n);pop();NSString*e=n?@"23 mm    ƒ/4    1/1000 s    ISO 400":@"23 mm    ƒ/5.6    1/500 s    ISO 200";txt(e,-150,267,18,0x3a3a3a);}
void sfoca(double a){static CIContext*k;if(!k)k=[CIContext contextWithOptions:nil];CGImageRef m=CGBitmapContextCreateImage(c);CIImage*x=[[CIImage imageWithCGImage:m]imageByClampingToExtent];x=[x imageByApplyingGaussianBlurWithSigma:16];CGImageRef o=[k createCGImage:x fromRect:CGRectMake(0,0,1280,720)];
CGContextSaveGState(c);CGContextTranslateCTM(c,0,720);CGContextScaleCTM(c,1,-1);CGContextSetAlpha(c,a);CGContextDrawImage(c,CGRectMake(0,0,1280,720),o);CGContextRestoreGState(c);CGImageRelease(o);CGImageRelease(m);}
void lampo(double u,int n,int blur){double enter=1-pow(1-fmin(1,u/.35),3),stay=1-ease((u-2.55)/.4),veil=enter*stay,op=fmin(1,u/.08+.4)*stay,sc=(.97+.01*u)*(.9+.1*enter),fl=u<.05?.75:.75*fmax(0,1-(u-.05)/.22);
if(blur)sfoca(veil);CGContextSetAlpha(c,.45*veil);box(0,0,1280,720,0,0);CGContextSetAlpha(c,op);CGContextBeginTransparencyLayer(c,NULL);CGContextSetAlpha(c,1);push(640,360,sc);card(n);pop();CGContextEndTransparencyLayer(c);
if(fl>0){CGContextSetAlpha(c,fl);box(0,0,1280,720,0xffffff,0);}CGContextSetAlpha(c,1);}
void ui(double t){
int j=t/5;double q=t-5*j;
box(0,0,1280,720,K,0);txt(@"STREETCUT    /    ANTEPRIMA DEL PROGETTO",66,34,17,A);
txt((@[@"Scegli il girato e le fotografie.",@"Sincronizza da solo.",@"Scegli come arriva la foto.",@"Esporta in MP4 o per Final Cut Pro."])[j],64,65,43,W);
box(64,151,1152,514,0x20242b,19);for(int i=0;i<3;i++)dot(93+i*23,177,7,(int[]){0xfc695e,0xffbc41,0x52cf69}[i]);txt(@"Palermo   /   Via Maqueda",508,165,18,W);
box(64,201,1152,1,0x404550,0);
for(int i=0;i<4;i++){if(i==j)box(80,227+i*62,211,48,0x3f454e,9);txt((@[@"01    Importa",@"02    Sincronizza",@"03    Monta",@"04    Esporta"])[i],96,238+i*62,19,i==j?A:G);}
txt(@"4K UHD   •   25 fps",96,603,17,G);
if(!j){for(int i=0;i<2;i++){double x=324+i*434,y=232+22*(1-ease(q-.65*i));push(x,y,.315);clip(0,0,1280,720);if(i)photo(1);else scene(q,0);pop();txt(i?@"Foto  /  X100VI":@"Video  /  GO Ultra",x,y+242,25,W);txt(q>1+i?(i?@"2 JPEG selezionati":@"1 MP4 selezionato"):@"Scegli cartella…",x,y+284,19,q>1+i?A:G);}}
else if(j<3){double v=j==1?2.36+.64*ease((q-1)/1.6):q+1;
push(324,225,.411);clip(0,0,1280,720);black=j==1&&q>=2.6;scene(v,0);camera(v,0);black=0;if(j==2&&q>2.2)lampo(q-2.2,0,0);pop();
txt(j==1?@"Riferimento":@"Fotografia",883,231,25,W);
if(j==1){push(885,285,.198);clip(0,0,1280,720);photo(0);pop();txt(q<2.6?@"Cerco lo schermo nero…":@"Schermo nero   ✓",883,446,20,q<2.6?G:A);txt([NSString stringWithFormat:@"Scarto   +%.2f s",v-2.36],883,480,20,q<2.6?G:A);}
else{txt(@"Durata                 3,0 s",884,293,21,W);txt(@"Comparsa          Lampo",884,337,21,W);txt(@"Audio ambiente    ✓",884,381,21,A);txt(@"Dati EXIF              ✓",884,425,21,A);}
for(int k=0;k<12;k++){push(324+70*k,565,.053);clip(0,0,1280,720);scene(k*.5,0);pop();}
double u=324+140*v;box(744,550,3,68,A,0);box(u-1,541,3,78,W,0);dot(u,541,6,W);txt(j==1?@"Istante dello scatto":@"Anteprima del montaggio",324,617,16,G);}
else{txt(@"Filmato o timeline modificabile",327,242,29,W);txt(@"Palermo.mp4     /     Palermo.fcpxmld",327,294,22,A);txt(@"3840 × 2160     /     25 fps     /     Stereo",327,336,19,G);
for(int i=0;i<2;i++){int x=326+i*408;push(x+174,406,.175);clip(0,0,1280,720);photo(i);pop();box(x,537,404,45,0x395d88,5);txt(i?@"POV   /   02":@"POV   /   01",x+14,547,18,W);box(x,587,404,27,0x226d60,4);for(int k=0;k<99;k++){double h=3+8*fabs(sin(k*33)*sin(k*4));ln(x+5+k*4,600-h,x+5+k*4,600+h,2,0x8cddc6);}}
box(326+815*ease(q/4),393,2,231,W,0);}
if(j==0||j==3){box(875,j?269:584,280,48,A,11);txt(j?(q>3?@"File controllato  ✓":@"Esporta in MP4"):@"Analizza i file",931,j?280:595,20,K);}
}
void frame(double t){
if(t<4){scene(1.7+t*.61,0);CGContextSetAlpha(c,.52);box(0,0,1280,720,K,0);CGContextSetAlpha(c,1);txt(@"PALERMO    /    STREET PHOTOGRAPHY",75,203,21,A);txt(@"StreetCut",65,222,127,W);txt(@"Dal video POV alla fotografia.",77,399,35,W);box(78,479,340*ease(t/2),5,A,0);}
else if(t<24)ui(t-4);
else if(t<38){int n=t>=31;double q=t-24-7*n;scene(q,n);camera(q,n);if(q<1.7){box(52,46,242,43,K,8);txt(@"SEQUENZA FINALE",71,55,18,W);}
if(q>=3&&q<6)lampo(q-3,n,1);}
else{box(0,0,1280,720,K,0);for(int i=0;i<2;i++){push(80+i*571,84,.43);clip(0,0,1280,720);photo(i);pop();}txt(@"StreetCut",77,432,77,W);txt(@"Demo illustrata   /   Interfaccia e dati simulati",81,547,25,A);txt(@"GO Ultra    +    X100VI    →    MP4 o Final Cut Pro",81,603,22,G);}
if(t>40.8){CGContextSetAlpha(c,ease(t-40.8));box(0,0,1280,720,K,0);CGContextSetAlpha(c,1);}
}
int main(){@autoreleasepool{void*b=malloc(1280*720*4);c=CGBitmapContextCreate(b,1280,720,8,5120,CGColorSpaceCreateDeviceRGB(),(CGBitmapInfo)kCGImageAlphaPremultipliedLast);CGContextTranslateCTM(c,0,720);CGContextScaleCTM(c,1,-1);NSGraphicsContext.currentContext=[NSGraphicsContext graphicsContextWithCGContext:c flipped:YES];for(int i=0;i<1050;i++)@autoreleasepool{frame(i/25.);fwrite(b,1,1280*720*4,stdout);}}}
