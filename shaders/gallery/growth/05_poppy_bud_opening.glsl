#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uOpen,uTime;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
#define S smoothstep
float sat(float a){return clamp(a,0.,1.);}
float sq(float a){return a*a;}
float hash(vec2 p){
 vec3 q=fract(p.xyx*vec3(.1031,.1030,.0973));
 q+=dot(q,q.yzx+33.33);
 return fract((q.x+q.y)*q.z);
}
float noise(vec2 p){
 vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y)-.5;
}
// Value and analytic slope of the cubic interpolant
vec3 relief(vec2 p){
 vec2 i=floor(p),f=fract(p),u=f*f*(3.-2.*f);
 float a=hash(i),b=hash(i+vec2(1,0)),c=hash(i+vec2(0,1)),d=hash(i+1.);
 float k=d-c-b+a;
 return vec3(a-.5+dot(vec2(b-a,c-a),u)+k*u.x*u.y,
             6.*f*(1.-f)*(vec2(b-a,c-a)+k*u.yx));
}
mat2 rot(float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c);}
float px,bloom,wind;
vec3 key,col;
float through;
void layer(vec3 pigment,float alpha){
 col+=through*alpha*pigment;
 through*=1.-alpha;
}
float cover(float d){return 1.-S(-px,px,d);}
vec3 field(vec2 p){
 float m=noise(p*1.7)+.42*noise(p*4.1)+.14*noise(p*9.);
 float glow=exp(-1.6*dot(p+vec2(.86,-.7),p+vec2(.86,-.7)));
 vec3 c=mix(vec3(.004,.016,.018),vec3(.055,.12,.085),sat(.35+m))*(.53+.36*p.y);
 c+=vec3(.22,.16,.065)*glow*(.8+m);
 for(int i=0;i<22;i++){
 float k=float(i);
 vec2 d=p-vec2(hash(vec2(k,7)),hash(vec2(k,9)))*vec2(3.,2.)+vec2(1.5,.8);
 float r=.035+.16*hash(vec2(k,4));
 c+=vec3(.21,.21,.12)*(.09+glow)*(1.-S(.28*r,1.4*r,length(d)));
 }
 return c;
}
void stalk(vec2 p){
 float x=p.x+.26*p.y-.32*p.y*p.y;
 float w=.039+.05*exp(min(0.,p.y*13.));
 if(p.y>.035||abs(x)>w+.04)return;
 float u=x/w;
 float hairs=hash(vec2(floor((p.y-abs(x)*.6)*230.),sign(x)));
 float h=cover(abs(x)-w-.029*hairs*hairs)*S(.76,1.,hairs)*(1.-S(.05,.4,abs(fract((p.y-abs(x)*.6)*230.)-.5)));
 
 float f=noise(vec2(x*550.,p.y*11.));
 layer(vec3(.125,.18,.036)*(.22+1.6*exp(-sq((u+.65)*2.5))+.23*f)*(.3+.7*S(.0,.21,-p.y)),cover(abs(x)-w));
 layer(vec3(.65,.59,.23),h*.35);
}
void petal(vec2 p,float id,float angle,float len,float width,float delay,float bend){
 if(through<.001)return;
 float a=S(delay,1.,bloom);
 vec2 q=rot(mix(.025*angle,angle,a)+.026*wind*a)*p;
 float l=mix(.698,len,a);
 float t=q.y/l;

 float b=mix(.305,width,a);
 float x=q.x/b-bend*t*t*a;
 if(id==5.){
   x=p.x/b+.09*a;
   t+=(.63-.34*x*x+.082*sin(7.*x+.5))*a;
 }
 if(t<-.08||t>1.19||abs(x)>1.16)return;
 // Compress the proximal pleats into a fan and bow the free margin.
 float fan=.54+.65*t;
 vec2 uv=vec2(x/fan,t)+id*7.;
 vec3 cr=relief(uv*vec2(4.,4.)+uv.yx*1.4);
 uv+=vec2(.105,.078)*cr.x;
 vec3 pleat=relief(uv*vec2(12,6)+uv.yx*2.7);
 float ripple=pleat.x;
 vec3 r=relief(uv*vec2(29,13)+ripple*.61);
 float ridge=r.x;
 float y=t-(.145*cr.x+.076*ripple+.047*ridge)*t*(.38+.62*a);
 float profile=mix(4.*y*(1.-y),(1.-sq((y-.51)*2.02))*(.31+1.29*y),a);
 if(id==5.)profile=mix(profile,4.*y*(1.-y),a);
 float d=(x*x-profile)*.21+.023*ripple+.01*ridge;
 if(d>.025)return;
 vec3 fibre=relief(uv*vec2(92,34)+ripple+cr.x*2.);
 float fine=fibre.x;
 float tiny=noise(uv*vec2(280,131)+ridge);
 float vein=exp(-abs(fine+.19*ridge)*32.);
 vec2 slope=(cr.yz*vec2(.48,.36)+pleat.yz*vec2(.29,.23)+r.yz*vec2(.16,.14)+fibre.yz*.148)*(1.56-.56*a);
 slope.y-=.47*x*slope.x;
 slope+=vec2(-.75*x,1.3*(.52-t));
 vec3 n=normalize(vec3(-rot(-mix(.025*angle,angle,a)-.026*wind*a)*slope,1.));
 float light=dot(n,key);
 float rim=exp(-abs(d)*107.);
 float trans=(.17+1.45*max(0.,light)+.38*abs(light))*(.74+.59*cr.x+.23*ridge+.22*fine+.29*tiny+.19*vein);
 if(id==5.)trans*=.58+.42*y;
 float base=S(.24,.51,y+.085*ripple+.11*x*x);
 if(id==5.)base=mix(base,1.,a);
 vec3 pigment=mix(vec3(.029,.005,.012),mix(vec3(.365,.002,.009),vec3(1.41,.041,.012),sat(.47*light+.53*y+cr.x*.6)),base);
 vec3 c=pigment*(trans+rim*.71)*(.18+.82*S(.03,.76,y));
 c+=vec3(.96,.49,.32)*(.12*pow(max(0.,dot(n,normalize(key+vec3(0,0,1.)))),16.)+.082*rim);
 layer(c,cover(d));
 if(id>2.)through*=1.-.55*exp(-max(0.,d)*98.);
}
void heart(vec2 p){
 vec2 q=(p-vec2(0,.336))*vec2(.87,1.27);
 float r=length(q);
 if(r>.33||through<.001)return;
 float theta=atan(q.y,q.x+.000001);
 float grain=noise(q*420.);
 vec2 cap=q-vec2(-.009,.019);
 float rad=length(cap),az=atan(cap.y,cap.x+.000001);
 float fl=cos(11.*az+.5);
 float amp=.18+.37*S(-.08,.05,cap.y-cap.x)+.1*fl+.19*grain;
 float edge=rad-.096-.004*fl-.003*grain;
 float ridge=abs(sin(5.5*az+.25))*rad;
 vec3 disk=mix(vec3(.215,.27,.071),vec3(.81,.58,.173),cover(ridge-.008+.004*grain));
 layer(disk*amp*(.48+.52*S(0.,.035,rad))+.12*exp(-abs(edge)*450.),cover(edge));
 layer(vec3(.079,.105,.022)*(.64+.32*cos(11.*theta)+.4*grain),cover(r-.105));
 for(int i=0;i<4;i++){
 float k=float(i),a=theta*5.729578+k*4.77+sin(theta*7.+k)*.23+.51*sin(18.*r+k);
 float seed=hash(vec2(mod(floor(a),36.),k));
 float h=.147+.033*k+.061*(seed-.5);
 vec2 d=vec2((fract(a)-.5)*r*.17453,r-h);
 float bead=length(d*vec2(1.,.58+seed*.23));
 vec3 pollen=mix(vec3(.049,.033,.055),vec3(.95,.49,.072),S(.6,.94,seed));
 layer(pollen*(.49+.63*S(-.009,.009,d.y-d.x)+.54*grain-.29*exp(-abs(d.x)*550.)),cover(bead-.0095-.003*grain));
 layer(vec3(.047,.027,.046)*(.41+seed+.38*grain),cover(abs(d.x)-.0027)*cover(d.y));
 }
 layer(vec3(.012,.004,.009),cover(r-.185));
 through*=.26+.74*S(.15,.32,r);

}
void casing(vec2 p,float side){
 float a=S(0.,.88,bloom);
 vec2 q=rot(side*a*(2.55+.14*side))*vec2(p.x-.104*a*a,p.y+.295*a*a);
 float t=q.y/mix(.79,.184,a);
 if(t<-.1||t>1.1)return;
 float w=mix(.352,.065,a);
 float x=q.x*side+.011*sin(6.*t)*side;
 if(x<-.02||x>w*1.13+.055)return;
 float f=noise(vec2(x*33.,t*7.)),g=noise(q*185.);
 float edge=w*sqrt(max(0.,4.*t*(1.-t)))*(1.12-.29*t);
 float d=max(max(-t,t-1.)*.52,max(-x-.008,x-edge))+.006*f+.003*g;
 if(d>.047)return;
 float hair=hash(vec2(floor((t+.66*x)*147.),side));
 float tip=fract((t+.66*x)*147.);
 float fur=(1.-S(.04,.34,abs(tip-.5)))*S(.12,.8,hair);
 layer(vec3(.88,.79,.46),.47*fur*cover(d-.037*hair*hair)*S(.03,.09,x)*S(-.003,.004,d));
 float u=x/max(edge,.001);
 float l=.26+1.13*exp(-sq((u*side+.61)*2.2))+.42*S(.86,1.,u);
 vec3 c=mix(vec3(.035,.073,.012),vec3(.41,.47,.079),sat(l*.64+f*.35+g*.34))*(l+.16*g);
 layer(c*(.18+.75*S(.0,.46,t))*(1.-.7*a),cover(d));
}
void main(){
 float phase=6.2831853*fract(uTime/3.);
 wind=sin(phase);
 bloom=mix(.5-.5*cos(phase),1.,sat(uOpen));
 float zoom=uCamMode==1?.415:1.;
 px=2.13*zoom/uResolution.y;
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)*px;
 vec2 p=rot(-.135+.037*wind)*(uv+vec2(.015,.375)+vec2(.042,-.035)*(1.-zoom));
 key=normalize(uLightMode==2?vec3(1.,.2,.055):uLightMode==3?vec3(-.43,.55,-.86):vec3(-.73,.72,.62));
 col=vec3(0.);
 through=1.;
 casing(p,1.);
 casing(p,-1.);
 petal(p,5.,0.,.54,.77,.18,0.);
 heart(p);
 petal(p,4.,-1.22,1.11,.63,.07,.12);
 petal(p,3.,1.18,1.15,.62,.13,-.13);
 petal(p,2.,.43,1.17,.72,.31,-.08);
 petal(p,1.,-.49,1.24,.64,.19,.16);
 if(through>.001)stalk(p);
 if(through>.001)col+=through*field(uv);
 vec3 v=max(col,vec3(.002,.0025,.003));
 v=clamp((v*(2.51*v+.03))/(v*(2.43*v+.59)+.14),.0,1.);
 v=pow(v,vec3(.4545))+.012*(hash(gl_FragCoord.xy)-.5);
 if(uLightMode==1)v=vec3(dot(v,vec3(.299,.587,.114)));
 fragColor=vec4(v,1.);
}
