#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
const float TAU = 6.28318530718;

float hash21(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float valueNoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.8, 0.6, -0.6, 0.8);
    for (int i = 0; i < 3; i++) {
        v += a * valueNoise2(p);
        p = m * p * 2.07 + vec2(13.1, 7.7);
        a *= 0.5;
    }
    return v;
}


// Amber earth seismic fissure | vfx_stylized/06
// David Hoskins hash without sine, Krzysztof Narkowicz filmic fit.
// See credit.md and THIRD_PARTY_NOTICES.md for original study credits.
// uOpen raises the split rock and expands the vent. Camera 1 close, 2 orbit.
// Lights 1 neutral, 2 grazing, 3 backlit.
float phase,ang,opening,pulse;
float sat(float x){return clamp(x,0.,1.);}
float jag(float z){
 float i=floor(z);
 return mix(hash21(vec2(i,13)),hash21(vec2(i+1.,13)),fract(z))-.5;
}
float faultAt(vec2 p,float opening){
 float z=p.y;
 float x=p.x-.36*jag(z*2.5)-.14*jag(z*6.)-.063*jag(z*17.);
 float d=max(abs(x)-(.185+.09*jag(z*4.))*opening,-z-.7);
 d=min(d,length((p+vec2(0,.44))*vec2(.84,1))-.76*opening+.085*jag(p.x*6.));
 for(int i=0;i<4;i++){
    float f=float(i),u=p.x*(i%2==0?1.:-1.);
    float a=abs(z-.21-.41*f-u*(i<2?.46:-.32)+.19*jag(u*4.+8.*f)+.08*jag(u*12.));
    d=min(d,max(-u,a-.105*opening+.079*u));
 }
 return d;
}
float fault(vec2 p){return faultAt(p,opening);}
// Clip a ray to a sheared, tapered polyhedron. The second closest
// halfspace at entry gives the approximate width of the ink line.
struct Hit{float t;vec3 n;float edge;float seed;};
Hit rocks(vec3 o,vec3 v,float limit){
 Hit h=Hit(limit,vec3(0,1,0),1.,-1.);
 for(int i=0;i<58;i++){
    float id=float(i),s=i%2==0?-1.:1.;
    vec2 r=hash22(vec2(id,7.1));
    vec2 a=hash22(vec2(id,23.));
    vec2 base;
    float height,rad,lean;
    if(i<2){base=vec2(.64*s,i==0?-.57:-.32);height=i==0?2.05:1.67;rad=i==0?.43:.39;lean=.41;}
    else if(i<4){base=vec2(.31*s,-.99);height=i==2?.87:1.28;rad=.231;lean=.18;}
    else if(i<6){base=vec2(1.07*s,.21);height=i==4?.81:.57;rad=.22;lean=.67;}
    else if(i<8){base=vec2(1.12*s,-.62);height=i==6?1.12:.92;rad=.245;lean=.73;}
    else if(i<12){base=vec2((.54+.39*a.x)*s,.13+.49*r.y);height=.2+.29*r.x;rad=.14;lean=.39;}
    else if(i>=42){

      base=vec2(s*(.55+.55*r.x),-.85+.94*a.y);
      rad=.094+.14*a.x; height=.29+1.08*r.y;
      if(i==55)height*=.62;
      lean=.26+.64*a.x;
    }
    else {
      base=vec2(s*(.48+1.42*r.x),-.8+2.82*r.y);
      rad=.036+.148*a.x*a.x;
      if(faultAt(base,1.10)<rad+.012||i==20)continue;
      height=rad*(.55+a.y); lean=.16;
    }
    height*=(i<12||i>=42)?opening:1.;
    vec2 tilt=vec2(s*lean,(a.y-.6)*.46);
    vec3 q=o-vec3(base.x,0,base.y),d=v;
    q.xz-=tilt*q.y;d.xz-=tilt*d.y;
    float t=clamp(-dot(q.xz,d.xz)/max(.000001,dot(d.xz,d.xz)),0.,h.t);
    if(length(q.xz+d.xz*t)>rad*1.65+.38)continue;
    float nearT=-100.,farT=100.,second=-100.;
    vec3 norm=vec3(0,1,0);
    float yaw=r.x*5.;
    for(int j=0;j<10;j++){
      float b=yaw+float(j)*1.04719755;
      vec3 n=vec3(cos(b),rad/height*(.42+.42*fract(b*1.37)),sin(b));
      float w=rad*(.78+.21*fract(b*2.28));
      if(j==6){n=vec3((a.y-.37)*3.,1.,r.x*2.-1.);w=height*.89;}
      if(j==7){n=vec3(-1.12*s,1.,-.88);w=height;}
      if(j==8){n=vec3(-s,rad/height*1.68,.24);w=rad*1.32;}
      if(j==9){n=vec3(0,-1,0);w=.42;}
      float den=dot(n,d),m=w-dot(n,q);
      float u=m/(abs(den)<1e-7?1e-7:den);
      if(den>=0.)farT=min(farT,u);
      else if(u>nearT){second=nearT;nearT=u;norm=n;}else second=max(second,u);
    }
    if(nearT>.0001&&nearT<min(farT,h.t)){
      norm.y-=dot(norm.xz,tilt);
      h=Hit(nearT,normalize(norm),min(farT-nearT,nearT-second),id);
    }
 }
 return h;
}
vec2 fracture(vec2 x){
 vec2 k=floor(x),f=x-k;
 float a=8.,b=8.,id=0.;
 for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
    vec2 g=vec2(i,j),r=g+.09+.82*hash22(g+k)-f;
    float d=dot(r,r);
    if(d<a){b=a;a=d;id=hash21(k+g);}
    else b=min(b,d);
 }
 return vec2(sqrt(b)-sqrt(a),id);
}
vec3 film(vec3 x){
 x=max(x,vec3(.0016));
 return .978*sqrt(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.));
}
void main(){
 phase=fract(uTime/3.);ang=phase*TAU;
 opening=.91+.19*sat(uOpen);
 pulse=.5+.5*cos(ang-2.25);
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 vec3 o=vec3(.84,2.81,4.45),target=vec3(0,.51,-.15);
 float lens=1.48-.115*sat(uOpen);
 target.y+=.115*sat(uOpen);
 if(uCamMode==1){o=vec3(-1.25,1.36,2.16);target=vec3(.16,.36,-.32);lens=1.79;}
 if(uCamMode==2){lens=1.29-.081*sat(uOpen);float a=.66*sin(ang);o=vec3(4.*sin(a),4.1,4.*cos(a));}
 vec3 f=normalize(target-o),x=normalize(cross(f,vec3(0,1,0))),y=cross(x,f);
 vec3 v=normalize(f*lens+x*uv.x+y*uv.y);
 vec3 l=normalize(uLightMode==2?vec3(-1,.23,.17):uLightMode==3?vec3(.38,.53,-1):vec3(-.68,.84,-.38));
 bool neutral=uLightMode==1;
 float energy=neutral?0.:.64+.64*pulse;
 float pool=-.165+.045*pulse;
 float t=-o.y/v.y;
 vec3 p=o+t*v,n=vec3(0,1,0);
 float z=fault(p.xz);
 bool wall=false;
 if(z<0.){
   float end=(pool-o.y)/v.y;
   for(int i=0;i<64;i++){
     t=min(t-z*.39,end);
     p=o+t*v;
     z=fault(p.xz);
     if(t>=end)break;
     if(z>-.001){
       vec2 e=vec2(.003,0);
       vec2 g=vec2(fault(p.xz-e)-fault(p.xz+e),fault(p.xz-e.yx)-fault(p.xz+e.yx));
       n=normalize(vec3(g.x,.00001,g.y));wall=true;break;
     }
   }
 }
 Hit h=rocks(o,v,t);
 bool rock=h.seed>=0.;
 if(rock){t=h.t;p=o+v*t;n=h.n;z=fault(p.xz);}
 vec2 st=p.xz+p.y*vec2(.64,-1.18);
 float grit=fbm2(st*34.);
 float mott=fbm2(st*6.);
 vec3 c;
 if(!rock&&!wall&&p.y<-.01){
   vec2 q=p.xz+vec2(.047*cos(ang+p.z*6.),.055*sin(ang-p.x*5.));
   vec2 cell=fracture(q*4.+fbm2(q*9.)*.72);
   float hot=sat(.07+1.4*exp(-cell.x*9.)+.38*pulse+.55*mott-.93*cell.y);
   c=vec3(.054,.008,.009)+energy*mix(vec3(.13,.004,.002),vec3(3.6,1.65,.18),mix(hot*hot,smoothstep(.35,.46,hot),.32));
   if(neutral)c=vec3(.065+.055*hot);
 }else{
   float sh=rocks(p+.004*n,l,6.).seed>=0.?.09:1.;
   float key=sat(dot(n,l))*sh;
   float light=.115+.28*smoothstep(.02,.09,key)+.57*smoothstep(.46,.54,key)+.26*key;
   float rim=1.-sat(dot(-v,n));
   vec3 warm=vec3(1.,.222,.021);
   if(rock){
      vec2 q=vec2(p.x+.61*p.z,p.y+.24*p.x-.3*p.z)+h.seed*.52;
      float bed=fbm2(q*vec2(8.,22.)+grit*.48);
      float scar=smoothstep(.45,.49,bed);
      vec2 flake=fracture(q*vec2(3.3,4.8)+.59*mott+.1*grit);
      float split=(1.-smoothstep(.007,.038,flake.x))*smoothstep(.24,.58,mott);
      vec3 clay=mix(vec3(.097,.026,.027),vec3(.52,.194,.072),sat(.11+.36*flake.y+.55*mott-.38*grit+.19*scar));
      c=clay*light*(.54+grit*.83+.22*scar)*(1.-split*.63);
      float sky=sat(dot(n,normalize(vec3(.57,.49,.83))));
      c+=vec3(.087,.061,.085)*sky*(.16+.84*scar)*smoothstep(.1,1.4,p.y);
      c+=vec3(.46,.31,.22)*rim*rim*(.19+light);
      c+=vec3(.81,.34,.089)*smoothstep(.56,.87,rim)*(.35+scar)*smoothstep(.4,1.6,p.y);
      float up=sat(dot(n,normalize(vec3(-p.x,-p.y-.14,-.43-p.z))));
      c+=energy*warm*(.07+up*1.24)*exp(-1.9*p.y-1.7*max(z,0.))*(.12+mott+.37*scar);
      c+=warm*energy*split*exp(-3.9*p.y)*1.4*smoothstep(.1,.4,p.y+.18-z);
      c+=vec3(.66,.29,.097)*light*(1.-smoothstep(.014,.039,h.edge))*scar;
      c*=smoothstep(.002,.012,h.edge)*.94+.06;
      c*=.58+.42*smoothstep(.0,.12,p.y);
   }else if(wall){
      c=vec3(.14,.025,.008)*light+energy*warm*(.23-8.*p.y)*(.36+grit);
   }else{
      vec2 tile=p.xz*.86+.5;
      vec2 seam=abs(fract(tile)-.5);
      float dist=.5-max(seam.x,seam.y);
      float r=length(p.xz+vec2(0,.36));
      vec2 cell=fracture(p.xz*1.85+.24*mott+.052*grit);
      float damage=exp(-2.9*z);
      float ao=1.;
      if(length(p.xz)<3.2){
        for(int i=0;i<5;i++){
          float a=float(i)*1.256637;
          Hit block=rocks(p+.001*n,vec3(cos(a),.49,sin(a)),.32);
          ao-=.17*(1.-smoothstep(.0,.32,block.t));
        }
      }
      c=vec3(.039,.047,.073)*(.52+hash21(floor(tile))*.43+.49*mott+.32*grit);
      c=mix(c,vec3(.18,.054,.027)*(.5+grit),1.-smoothstep(.055,.07,abs(r-4.)));
      c*=light*(.2+.8*smoothstep(.005,.016,dist))*(1.-damage*.46);
      c+=energy*warm*(.13*damage+.9*exp(-z*26.))*(.2+mott);
      c+=energy*warm*(1.-smoothstep(.012,.053,cell.x))*damage*1.85*smoothstep(.27,.61,mott);
      c*=ao;
   }
 }
 float haze=smoothstep(4.7,12.,t);
 c=mix(c,vec3(.014,.016,.035),haze);
 if(!neutral){
   // Expanding ochre ash in a low pair of turbulent banks.
   for(int i=0;i<12;i++){
      float id=float(i);
      float side=i%2==0?-1.:1.;
      vec2 seed=hash22(vec2(id,5.));
      float age=fract(phase+seed.x);
      vec3 center=vec3(side*(.96+age*1.04),.03+age*age*.63,.04+seed.y*.76);
      float radius=.14+.38*age;
      float u=dot(center-o,v);
      vec3 local=(o+u*v-center)/radius;
      float d=dot(local,local);
      if(d>=1.||u-radius>t)continue;
      float span=sqrt(1.-d);
      float len=max(0.,min(span,(t-u)/radius)+span);
      vec3 w=v*v;
      vec2 drift=seed*9.-age;
      float dens=dot(w,vec3(fbm2(local.yz*2.6+drift),fbm2(local.xz*2.6+drift),fbm2(local.xy*2.6+drift)));
      float ash=smoothstep(.22,.55,len*.42+dens*.62-.25)*sin(age*3.141593);
      vec3 ochre=mix(vec3(.16,.048,.027),vec3(.83,.32,.071),smoothstep(.45,.49,dens-.16*local.y));
      c=mix(c,ochre,1.-exp(-ash*len*.41));
   }
   // Project finite luminous trajectories with solid depth occlusion.
   for(int i=0;i<114;i++){
      float id=float(i);
      vec2 a=hash22(vec2(id,32.)),b=hash22(vec2(id,91.));
      float age=fract(phase+.36*b.x+.48*b.x*b.x);
      float life=.26+.32*b.y,u=age/life;
      if(u>=1.)continue;
      vec3 pos=vec3((a.x-.5)*.46,pool+4.*u*(1.-u)*(5.65*life*life),-.46+(b.x-.5)*.44);
      pos.xz+=u*(a-.5)*vec2(.48,.42);
      vec3 rel=pos-o;
      float depth=dot(rel,v);
      if(depth>=t)continue;
      vec3 dif=rel-v*depth;
      vec3 velocity=vec3((a.x-.5)*.48,22.6*life*life*(1.-2.*u),(a.y-.5)*.42);
      vec2 vel=vec2(dot(velocity,x),dot(velocity,y));
      vec2 offset=vec2(dot(dif,x),dot(dif,y));
      float trail=clamp(dot(offset,vel)/max(dot(vel,vel),1e-6),0.,.005/life);
      float d=length(offset-trail*vel);
      float size=.002+.011*a.y*a.y;
      c+=vec3(2.6,.79,.077)*smoothstep(0.,.058,t-depth)*smoothstep(0.,.08,min(u,1.-u))*(1.-smoothstep(size*.55,size+.003,d)+.17*exp(-d*63.));
   }
   vec3 rel=vec3(0,.08,-.43)-o;
   vec3 dif=rel-v*clamp(dot(rel,v),0.,t);
   c+=vec3(1.,.19,.013)*energy*.49*exp(-3.5*length(dif));
 }
 c=film(c*(1.-.43*dot(uv,uv)));
 if(neutral)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
