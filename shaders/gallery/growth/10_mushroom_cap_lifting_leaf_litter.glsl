#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uCamMode,uLightMode;
out vec4 fragColor;
const float tau=6.2831853;
float aa,key;
float sat(float a){return clamp(a,0.,1.);}
float sq(float a){return a*a;}
float hash(vec2 p){
 vec3 q=fract(p.xyx*vec3(.1031,.1030,.0973));
 q+=dot(q,q.yzx+33.33);
 return fract((q.x+q.y)*q.z);
}
float n(vec2 p){
 vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 // Four lattice corners in one integer avalanche.
 uint base=uint(int(i.x))*1597334677u+uint(int(i.y))*3812015801u;
 uvec4 v=base+uvec4(0u,1597334677u,3812015801u,1114383182u);
 v=(v^(v>>16u))*2246822519u;
 vec4 a=vec4(v)*(1./4294967296.);
 vec2 m=mix(a.xz,a.yw,f.x);
 return mix(m.x,m.y,f.y);
}
float fb(vec2 p){return .53*n(p)+.27*n(p*2.24)+.14*n(p*4.9)+.06*n(p*11.);}
vec3 forest(vec2 p){
 float haze=fb(p*vec2(4,1.6))+ .3*n(p*8.);
 vec3 c=mix(vec3(.004,.011,.014),vec3(.19,.275,.122),sq(haze)*smoothstep(-.7,.8,p.y));
 for(int j=0;j<3;j++){
 vec2 q=p*(3.+float(j)*1.7)+float(j)*38.;
 vec2 id=floor(q);float h=hash(id);
 float d=length(fract(q)-.29-.42*vec2(hash(id+2.),hash(id+7.)));
 c+=vec3(.56,.63,.32)*smoothstep(.55,1.,h)*(1.-smoothstep(.115,.29,d))*sq(haze)*smoothstep(-.55,.6,p.y);
 }
 return c*(.21+1.32*exp(-sq(p.x+.8)-sq(p.y-.7)));
}
void leaf(inout vec3 c,vec2 p,vec2 root,vec2 tip,float width,float bend,float seed,float intensity,float blur){
 vec2 axis=tip-root;float len=length(axis);axis/=len;
 vec2 q=p-root;float x=dot(q,axis)/len;
 if(x<-.04||x>1.04)return;
 float s=max(0.,4.*x*(1.-x));
 float y=(dot(q,vec2(-axis.y,axis.x))-bend*s)/width;
 if(abs(y)>1.6)return;
 vec2 uv=vec2(x,y*.3)+seed;
 float wr=fb(uv*7.)-.5;
 y+=.29*wr+.057*sin(x*15.+seed);
 float a=abs(y),b=pow(s,.72)*(.81+.32*x);
 float rib=x*9.7-2.55*a+.65*a*a+wr*.39;
 float edge=(a-b+.058*sin(5.6*rib)+.16*wr+.13*(n(uv*89.)-.5))*width;
 edge=max(edge,max(-x,x-1.)*len);
 float w=aa+blur;
 if(edge>w+.128)return;
 float contact=seed==12.?1.-smoothstep(-.1,.04,y):seed==16.?smoothstep(-.04,.1,y):1.;
 c*=1.-.73*contact*(1.-smoothstep(-.016,.119,edge))*(1.-smoothstep(.82,1.11,x));
 if(edge>w)return;
 if(blur>0.){
 vec3 soft=vec3(.13,.056,.018)*(.52+wr+.18*sin(6.*y)+.23*cos(rib*tau)+.43*exp(-a*13.)+.24*n(uv*28.));
 c=mix(c,soft*intensity,1.-smoothstep(-w,w,edge));
 return;
 }
 float vein=abs(fract(rib)-.5);
 float dirt=fb(uv*39.);
 float m=n(uv*213.);
 float light=.46+.23*sin(5.*y+seed+wr*3.)+.135*cos(rib*tau)+.51*wr;
 vec3 col=mix(vec3(.052,.014,.005),vec3(.74,.263,.038),sat(wr*1.24+dirt*.81));
 col*=max(.055,light)*(.61+.75*m);
 col*=mix(vec3(.31,.45,.34),vec3(1.28,1.04,.83),smoothstep(.04,.9,x+wr));
 col+=vec3(.8,.32,.065)*sq(sat((a-.36)*1.45))*max(.0,light)*smoothstep(.52,.85,x);
 col*=.63+.37*smoothstep(.23,.41,dirt);
 col+=vec3(.29,.125,.038)*(1.12*exp(-vein*29.)+1.44*exp(-a*35.)+.49*exp(-abs(edge)*270.));
 float branch=abs(fract(15.*a+wr*.81+vein*3.)-.5);
 col+=vec3(.18,.084,.016)*exp(-branch*28.)*sat(.9-vein*1.75);
 col+=vec3(.045,.064,.061)*sq(dirt)+vec3(.27,.18,.09)*smoothstep(.69,.91,m)*sq(sat(light));
 col*=.55+.6*smoothstep(.21,.78,dirt);
 if(uLightMode==3)col*=vec3(1.83,1.2,.63);
 c=mix(c,col*intensity,1.-smoothstep(-w,w,edge));
}
void cap(inout vec3 c,vec2 p,vec2 center,float r,float tilt,float h,float id){
 vec2 q=(p-center)/r;
 float x=q.x;
 if(abs(x)>1.08||q.y>h+.26)return;
 float y=q.y-tilt*x;
 float w=aa/r;
 float t=max(0.,-y);
 if(p.y<-.81)return;
 float sx=(x+.11*sin(t*2.)+.06*t)/(.15+.11*exp(-t*6.)+.035*t);
 if(abs(sx)<1.+w*6.&&y<.12){
 float fiber=fb(vec2(sx*24.+.75*sin(t*5.),t*3.)+id);
 float shade=(.16+.84*sat(.61-sx*key*.62))*(.32+fiber*1.25)*smoothstep(.095,.96,t)*smoothstep(-.69,-.04,p.y);
 vec3 stem=vec3(.88,.63,.37)*shade+vec3(.039,.019,.009);
 c=mix(c,stem,(1.-smoothstep(1.-w*5.,1.+w*5.,abs(sx)))*smoothstep(-.81,-.65,p.y));
 }
 if(y<-.52)return;
 vec2 uv=vec2(x,y/h)+id;
 float lump=fb(uv*3.)-.5;
 float rim=.021*sin(x*6.+id)+.014*sin(13.*x+id)+lump*.052;
 y-=rim;
 float e=sqrt(max(0.,1.-x*x));
 
 float d=length(vec2(x,y/(y<0.?.34:h)))-1.-.039*lump;
 if(d>2.*w)return;
 float front=y+.044*e;
 float side=sat(.5-.5*x*key);
 vec3 col;
 if(front<0.){
 float z=-front/.296+.125;
 float rad=length(vec2(x,z));
 float ang=atan(x,z);
 float g=ang*13.+.18*sin(ang*18.+id)+lump+.22*rad+.13*n(uv*18.);
 float thin=smoothstep(.54,.97,rad)*(.5+.5*sin(21.*ang));
 
 float flute=.5+.5*cos(g*tau);
 flute=mix(flute,.5+.5*cos(2.*g*tau),thin*.65);
 flute=mix(flute,.48,smoothstep(.18,.66,15.*w/max(.01,rad)));
 col=vec3(1.,.47,.16)*(.15+.9*side)*(.13+.74*flute)*(.04+.72*rad)*(.75+.46*n(uv*95.));
 col+=vec3(.61,.37,.18)*exp(-abs(d)*18.);
 // Continue the same projected stipe behind the near lip.
 col=mix(col,c,smoothstep(.22,.54,z)*(1.-smoothstep(1.-w*5.,1.+w*5.,abs(sx))));
 }else{
 float v=max(0.,(y-.055)/h);
 float z=sqrt(max(.001,1.-sq(x)-sq(v)));
 vec3 N=normalize(vec3(x,v*1.26,z));
 float diffuse=sat(dot(N,normalize(vec3(-key,.78,uLightMode==3?-1.2:.31))));
 float spec=pow(sat(dot(N,normalize(vec3(-key*.43,.84,.72)))),32.);
 float spots=fb(uv*22.);
 float oil=n(uv*68.);
 spec*=.46+2.3*sq(oil);
 
 float pore=n(uv*245.);
 float line=n(vec2(atan(x,z)*86.+lump*4.,y*8.));
 vec3 pigment=mix(vec3(.24,.026,.006),vec3(1.05,.28,.026),sat(.48+lump+spots*.45+.28*line-.32*v));
 pigment=mix(vec3(1.,.735,.39),pigment,smoothstep(.008,.076,front+.048*(line-.5)));
 col=pigment*(.068+diffuse*1.09+side*.13+exp(-front*12.)*.39)*(.68+.32*pore+.28*spots);
 col+=vec3(.93,.83,.62)*spec*sq(spots)*1.39+vec3(.06,.103,.122)*sq(1.-z)*v;
 col+=vec3(1.,.57,.19)*exp(-max(0.,-d)*36.)*(.25+side);
 // Moisture beads in cap coordinates, with canopy glint and internal caustic.
 vec2 cell=uv*13.;
 vec2 tile=floor(cell);
 float size=hash(tile);
 if(size>.73){
 vec2 drop=(fract(cell)-.32-.36*vec2(hash(tile+11.),hash(tile+3.)))/(.052+.21*sq((size-.73)/.27));
 float dd=dot(drop,drop);
 float lens=1.-smoothstep(.64,1.15,dd);
 col*=1.-.54*lens;
 col+=lens*(.32*pigment*sat(-drop.y)+vec3(2.8,2.6,2.2)*exp(-31.*(sq(drop.x+.31)+sq(drop.y-.38))))*(diffuse+.21);
 }
 col+=vec3(.33,.23,.11)*smoothstep(.83,.99,pore)*smoothstep(.46,.73,oil);
 if(uLightMode==3)col+=vec3(1.4,.41,.047)*sq(1.-z)*(.62+spots);
 }
 col*=.29+.71*smoothstep(-.72,-.15,p.y);
 c=mix(c,col,1.-smoothstep(-w,w,d));
}
void main(){
 vec2 p=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
 aa=2./uResolution.y;
 // Phase offset separates the two surges.
 float time=tau*fract(uTime/3.);
 float g=.5-.5*cos(time+.18),k=.5-.5*cos(time-.41);
 vec2 A=vec2(-.13-.061*g,-.46+.71*g),B=vec2(.52+.046*k,-.54+.42*k);
 float R=.394+.215*g,S=.241+.136*k;
 if(uCamMode==1){p=p/2.5+A+vec2(-.14,.073);aa/=2.5;}
 key=uLightMode==2?-1.65:1.;
 vec3 c=vec3(.01);
 if(p.y>-.73)c=forest(p);
 if(p.y<.04){
 float soil=fb(p*vec2(8.,11.));
 float moss=n(p*55.);
 c=mix(c,vec3(.068,.093,.021)*sq(moss*soil*2.)*smoothstep(-1.14,-.41,p.y)+.006,1.-smoothstep(-.53,-.32,p.y-.39*(soil-.5)-.11*moss));
 }
 cap(c,p,vec2(-.74,-.59+.16*k),.20+.06*k,.24,.88,8.);
 cap(c,p,A,R,.089,.86,1.);
 cap(c,p,B,S,-.16,1.02,4.);
 cap(c,p,vec2(.16,-.66+.16*g),.148+.045*g,-.08,.95,11.);
 // Tangent angles from fixed leaf bases to expanding cap profiles.
 vec2 L=vec2(-1.48,-.83),D=vec2(1.37,-.68);
 float a=atan(A.y-L.y,A.x-L.x)+asin(.84*R/length(A-L))+.09*uOpen;
 float b=atan(B.y-D.y,D.x-B.x)+asin(.83*S/length(B-D))+.12*uOpen;
 leaf(c,p,L,L+1.856*vec2(cos(a),sin(a)),.168,.044,12.,.92,.0);
 leaf(c,p,D,D+1.24*vec2(-cos(b),sin(b)),.185,-.016,16.,.71,.0);
 leaf(c,p,vec2(-1.51,-.95),vec2(.024,-.59+.24*g),.224,-.07,3.,.65,.0);
 leaf(c,p,vec2(1.54,-.85),vec2(-.06,-.67+.12*k),.246,-.012,5.,.69,.0);
 leaf(c,p,vec2(-.85,-1.25),vec2(1.22,-.71),.224,.088,8.,.39,.006);
 leaf(c,p,vec2(-1.76,-.78),vec2(-.12,-.93),.24,.075,19.,.29,.013);
 c*=1.08/(1.+.32*dot(p,p));
 c+=vec3(.003,.005,.007);
 c=sqrt(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
