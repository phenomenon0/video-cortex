#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-optics-lib-10-cylindrical-anamorphic-lens
// Cylindrical anamorphic lens | plano-convex glass on a registration target
// ACES fit by Krzysztof Narkowicz, see THIRD_PARTY_NOTICES.md.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime, uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float IOR=1.517, H=.46, R=.84, W=.59, Z=.89, CY=H-.48;
float sq(float x){return x*x;}
float noise(vec2 p){
    uvec2 k=uvec2(ivec2(floor(p)));
    uint v=(k.x*2246822519u)^(k.y*3266489917u);
    v=(v^(v>>13u))*2246822519u;
    return float(v>>8u)/16777216.-.5;
}
float aa;
vec3 lamp;
float ink(float d){return 1.-smoothstep(-aa,aa,d);}
float line(float x,float w){return ink(abs(x)-w);}
float box(vec2 q,vec2 b){vec2 d=abs(q)-b;return max(d.x,d.y);}
vec3 target(vec2 p){
    float grain=noise(p*400.)+.45*noise(p*170.);
    if(box(p,vec2(1.51,1.15))>0.)
        return vec3(.017,.023,.031)*(1.+.16*grain+.06*noise(p*vec2(12,650)));
    vec2 id=floor(p/.36+.5),q=p-.36*id;
    float r=length(q);
    vec3 paper=vec3(.014,.042,.072),white=vec3(.77,.84,.78),red=vec3(.96,.101,.022);
    vec3 paint=mod(id.x+2.*id.y,3.)<.5?red:white;
    float mark=line(r-.083,.015);
    if(mod(id.y,2.)>.5)mark=ink(r-.061);
    if(id.x==0.&&id.y==0.){
        paint=red;
        mark=max(line(r-.108,.014),ink(r-.026));
        mark=max(mark,ink(r-.135)*line(min(abs(q.x),abs(q.y)),.0025));
    }
    if(abs(id.y)>2.||abs(id.x)>3.)mark=0.;
    // Leave a clear disk in the print around each locating foot.
    float mount=length(abs(p)-vec2(.513,.752));
    if(abs(id.y)==2.&&abs(id.x)==1.)mark=line(r-.048,.010);
    vec3 c=mix(paper,paint,mark);
    c=mix(c,white*.35,line(mount-.083,.002));
    vec2 b=abs(p);
    float ruler=line(box(p,vec2(1.335,1.01)),.002);
    vec2 t=abs(mod(b+.018,.036)-.018);
    vec2 major=abs(mod(b+.09,.18)-.09);
    vec2 len=mix(vec2(.021),vec2(.054),step(major,vec2(.01)));
    ruler=max(ruler,line(t.x,.002)*ink(abs(b.y-.945)-len.x*.5)*ink(b.x-1.27));
    ruler=max(ruler,line(t.y,.002)*ink(abs(b.x-1.27)-len.y*.5)*ink(b.y-.91));
    c=mix(c,white*.66,ruler);
    return c*(1.+.13*grain);
}
// Surface of revolution for each pedestal, with a resilient black seat.
vec2 post(vec3 p){
    float r=length(abs(p.xz)-vec2(.513,.752)),y=p.y;
    vec2 d=vec2(r-.061,abs(y-.031)-.023);
    float base=length(max(d,0.))+min(max(d.x,d.y),0.)-.008;
    float stem=max(r-.033,abs(y-.235)-.19);
    float collar=max(r-.048,abs(y-.079)-.017);
    collar=max(collar,(r+abs(y-.079)-.059)*.707);
    stem=min(stem,collar);
    float shoulder=max(r-.061,abs(y-.409)-.019);
    shoulder=max(shoulder,(r+abs(y-.409)-.075)*.707);
    float seat=max(r-.048,abs(y-.444)-.016);
    float metal=min(base,min(stem,shoulder));
    return seat<metal?vec2(seat,2):vec2(metal,1);
}
vec3 studio(vec3 d,vec3 p){
    vec3 a=normalize(d+.18*p);
    vec2 uv=a.xz/max(.12,a.y);
    float dx=uLightMode==2?.4:uLightMode==3?-.35:0.;
    uv.x+=dx;
    vec3 c=mix(vec3(.025,.039,.055),vec3(.25,.38,.52),smoothstep(-.3,.8,a.y));
    float front=1.-smoothstep(-.04,.04,box(uv-vec2(-.85,-.54),vec2(.075,1.5)));
    float rim=1.-smoothstep(-.06,.06,box(uv-vec2(1.27,-.33),vec2(.034,1.23)));
    float broad=1.-smoothstep(-.2,.2,box(uv-vec2(-1.56,-.66),vec2(.39,1.66)));
    c+=smoothstep(.04,.18,a.y)*(vec3(.74,.9,1.)*(front*2.35+broad*.92)+vec3(1.,.83,.6)*rim*5.);
    c+=vec3(3.,3.7,4.)*exp(-sq((a.x-.45)/.12)-sq((a.y-.06)/.5));
    return c;
}
vec3 board(vec2 p){
    vec2 dl=lamp.xz/lamp.y;
    vec2 a=abs(p)-vec2(.513,.752);
    vec2 v=dl*sign(p)*H;
    float h=clamp(-dot(a,v)/max(.0001,dot(v,v)),0.,1.);
    float sh=smoothstep(.023,.082+h*.11,length(a+v*h));
    float ao=smoothstep(.052,.117,length(a));
    vec2 projected=p+dl*(H+.14);
    float mask=1.-smoothstep(-.09,.09,box(projected,vec2(W,Z)));
    // Integrate the irradiance of refracted parallel rays across the powered axis.
    float flux=0.;
    if(abs(projected.y)<1.05){
        for(int i=0;i<40;i++){
            float x=((float(i)+.5)*.05-1.)*W;
            float y=sqrt(R*R-x*x);
            vec3 n=vec3(x,y,0)/R;
            vec3 g=refract(-lamp,n,1./IOR);
            vec3 air=refract(g,vec3(0,1,0),IOR);
            float hit=x-g.x*(CY+y-H)/g.y-air.x*H/min(-.001,air.y);
            flux+=max(0.,dot(n,lamp))*exp(-sq((p.x-hit)/.064))*.05*W/(.1134*lamp.y*n.y);
        }
        flux*=1.-smoothstep(.77,1.05,abs(projected.y));
    }
    float light=.85+.29*exp(-dot(p+.4,p+.4)*.7);
    if(box(p,vec2(1.51,1.15))>0.){
        float edge=box(p,vec2(1.51,1.15));
        light*=.58+.42*smoothstep(0.,.028,edge);
        flux=0.;
    }
    return target(p)*light*(.45+.55*ao)*(.35+.65*sh)*(.99-.52*mask+.46*flux);
}
vec3 outside(vec3 o,vec3 d){
    if(d.y>=-.001)return studio(d,o);
    float far=-o.y/d.y,t=.0001;
    for(int i=0;i<72;i++){
        if(t>=far)break;
        vec3 p=o+t*d;
        vec2 m=post(p);
        if(m.x<.00015){
            vec2 e=vec2(.00012,0);
            vec3 n=normalize(vec3(post(p+e.xyy).x-post(p-e.xyy).x,post(p+e.yxy).x-post(p-e.yxy).x,post(p+e.yyx).x-post(p-e.yyx).x));
            vec3 ray=reflect(d,n);
            vec3 env=studio(ray,p);
            env+=vec3(1.6,1.4,1.1)*exp(-sq((ray.x+.73)/.12));
            env*=.45+.55*smoothstep(.03,.11,ray.y+.08);
            if(n.y>.9){
                vec2 q=abs(p.xz)-vec2(.513,.752);
                env*=.5+1.3*sq(dot(normalize(q+vec2(.00001)),vec2(.6,.8)))+.13*sin(length(q)*1400.);
            }
            if(m.y==2.)return .012+.038*env;
            return vec3(.83,.435,.135)*(.068+.79*env)*(.68+.32*smoothstep(0.,.07,p.y))*(1.+.10*noise(vec2(620.*p.y,0)));
        }
        t+=m.x;
    }
    return board(o.xz+d.xz*far);
}
// Intersect paired planes and the circular surface as a convex interval.
void plane(vec3 o,vec3 d,vec3 n,float h,inout vec4 lo,inout vec4 hi){
    float s=dot(n,d),dist=h-dot(n,o);
    if(abs(s)<1.e-7){if(dist<0.)lo.w=1000.;return;}
    float t=dist/s;
    if(s<0.&&t>lo.w)lo=vec4(n,t);
    if(s>0.&&t<hi.w)hi=vec4(n,t);
}
bool glass(vec3 o,vec3 d,bool inside,out vec4 hit){
    vec2 q=o.xy-vec2(0,CY);
    float a=max(1.e-9,dot(d.xy,d.xy)),b=dot(q,d.xy);
    float disc=b*b-a*(dot(q,q)-R*R);
    if(disc<0.)return false;
    vec2 ts=(-b+vec2(-1,1)*sqrt(disc))/a;
    vec4 lo=vec4((q+d.xy*ts.x)/R,0,ts.x),hi=vec4((q+d.xy*ts.y)/R,0,ts.y);
    plane(o,d,vec3(0,-1,0),-H,lo,hi);
    for(int i=-1;i<=1;i+=2){
        float s=float(i);
        plane(o,d,vec3(s,0,0),W,lo,hi);
        plane(o,d,vec3(0,0,s),Z,lo,hi);
        plane(o,d,vec3(s,-1,0),W-H-.012,lo,hi);
        plane(o,d,vec3(0,-1,s),Z-H-.012,lo,hi);
        plane(o,d,vec3(s,0,1),W+Z-.013,lo,hi);
        plane(o,d,vec3(s,0,-1),W+Z-.013,lo,hi);
        plane(o,d,vec3(s,.42,0),W+.42*(CY+sqrt(R*R-W*W))-.009,lo,hi);
    }
    hit=inside?hi:lo;
    hit.xyz=normalize(hit.xyz);
    return lo.w<hi.w&&hit.w>0.;
}
float fresnel(float cosine,float transmitted){
    return .5*(sq((cosine-IOR*transmitted)/(cosine+IOR*transmitted))+
               sq((IOR*cosine-transmitted)/(IOR*cosine+transmitted)));
}
// Fine ground end faces diffuse internal light while the optical surfaces stay polished.
vec3 groundEnd(vec3 p){
    float top=CY+sqrt(max(0.,R*R-p.x*p.x))-p.y;
    float low=p.y-H;
    float edge=min(min(top,low),W-abs(p.x));
    float grit=noise(p.xy*540.)+.55*noise(p.xy*252.);
    float shade=.045+.20*exp(-sq((p.x+.29)/.36))+.21*exp(-top*20.);
    shade*=.32+.68*smoothstep(.0,.085,low);
    return vec3(.34,.78,.86)*shade*(1.+.32*grit)+vec3(.26,.59,.64)*exp(-max(0.,edge)*420.);
}
vec3 trace(vec3 eye,vec3 d){
    vec4 hit;
    if(!glass(eye,d,false,hit))return outside(eye,d);
    vec3 p=eye+d*hit.w,n=hit.xyz;
    if(abs(n.z)>.99)return groundEnd(p)+.12*studio(reflect(d,n),p);
    vec3 v=refract(d,n,1./IOR);
    float f=fresnel(-dot(d,n),-dot(v,n));
    vec3 c=f*outside(p,reflect(d,n));
    vec3 weight=vec3(1.-f);
    for(int i=0;i<8;i++){
        if(!glass(p,v,true,hit))break;
        p+=v*hit.w;
        n=hit.xyz;
        weight*=exp(-vec3(.64,.105,.19)*hit.w);
        if(abs(n.z)>.99){
            c+=weight*groundEnd(p)*.66;
            break;
        }
        vec3 exitRay=refract(v,-n,IOR);
        if(dot(exitRay,exitRay)>.1){
            float bounce=fresnel(dot(exitRay,n),dot(v,n));
            c+=weight*(1.-bounce)*outside(p,exitRay);
            weight*=bounce;
            if(weight.g<.018)break;
        }
        v=reflect(v,n);
    }
    return c+.006;
}
void main(){
    float phase=6.28318530718*fract(uTime/3.);
    float az=.045+.34*cos(phase-1.37);
    float elevation=.59+.085*sin(phase-1.37);
    vec3 at=vec3(0,.29,.04);
    if(uCamMode==1)at=vec3(.29,.48,.66);
    vec3 eye=at+5.5*vec3(sin(az)*sin(elevation),cos(elevation),cos(az)*sin(elevation));
    vec3 f=normalize(at-eye),r=normalize(cross(f,vec3(0,1,0))),u=cross(r,f);
    lamp=normalize(uLightMode==2?vec3(-1,.58,.21):uLightMode==3?vec3(.21,1,-.96):vec3(-.48,1,.27));
    float focal=uCamMode==1?10.5:4.14;
    float size=max(1.,min(uResolution.y,.75*uResolution.x));
    aa=6.1/(focal*size);
    vec3 c=vec3(0);
    for(int i=0;i<4;i++){
        vec2 jitter=vec2(i==0||i==1?-.25:.25,(i%2==0)?-.25:.25);
        vec2 uv=(2.*(gl_FragCoord.xy+jitter)-uResolution)/size;
        c+=.25*trace(eye,normalize(focal*f+r*uv.x+u*uv.y));
    }
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    c=max(c,vec3(.003));
    c=(c*(2.51*c+.03))/(c*(2.43*c+.59)+.14);
    fragColor=vec4(pow(clamp(c,0.,1.),vec3(.454545)),1.);
}
