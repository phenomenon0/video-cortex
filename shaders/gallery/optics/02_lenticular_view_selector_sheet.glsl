#version 300 es
// Lenticular view-selector sheet
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-optics-lib-02-lenticular-view-selector-sheet
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uOpen;
out vec4 fragColor;

float hashCell(ivec2 p) {
    uint h = uint(p.x)*2246822519u + uint(p.y)*3266489917u + 1597334677u;
    h ^= h >> 16u;
    h *= 2246822519u;
    return float(h ^ (h >> 13u)) / 4294967295.;
}

float noise2(vec2 p) {
    ivec2 i=ivec2(floor(p));
    vec2 f=fract(p);
    f *= f*(3.-2.*f);
    return mix(mix(hashCell(i),hashCell(i+ivec2(1,0)),f.x),
               mix(hashCell(i+ivec2(0,1)),hashCell(i+ivec2(1)),f.x),f.y);
}

float cloud(vec2 p) {
    float n=0., weight=.53;
    for(int i=0;i<5;i++) {
        n+=weight*noise2(p);
        p=mat2(1.67,1.21,-1.21,1.67)*p+vec2(5.1,7.6);
        weight*=.48;
    }
    return n;
}

uniform float uTime;
uniform int uLightMode;
uniform int uCamMode;
const float TAU=6.28318530718;
const float P=.0048, R=.0055, H=.0135, B=.0018;
const vec2 S=vec2(.48,.304);
float px;
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float disk(float d){return 1.-smoothstep(-px*.6,px*.6,d);}
float outline(float d,float w){return disk(abs(d)-w);}
float edge(vec2 p){
    vec2 b=abs(p)-S+.026;
    return length(max(b,0.))+min(max(b.x,b.y),0.)-.026;
}
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
// Local crater profiles, with raised lips and opposing floor / rim lighting.
float impact(vec2 p,float scale){
    vec2 v=p*scale;
    ivec2 id=ivec2(floor(v));
    float h=hashCell(id);
    float r=.078+.265*h*h;
    vec2 q=fract(v)-.5+(.91-2.6*r)*(vec2(hashCell(id+31),hashCell(id-42))-.5);
    float d=length(q)/r;
    float a=dot(q,vec2(-.82,.57))/r;
    return (bell((d-1.04)*7.)*(.18+.33*a)-bell((d-.73)*4.)*(.115+.41*a)-.09*disk(d-.83))*smoothstep(.5,1.5,r/(px*scale*5.));
}
float moon(vec3 n){
    vec2 t=n.xy/(.71+.29*n.z);
    vec2 radial=t;
    t+=.011*vec2(noise2(t*29.),noise2(t*30.+55.));
    float rock=cloud(t*21.);
    float sea=cloud(t*3.8+7.)+.17*(rock-.5);
    float basalt=smoothstep(.51,.59,sea-.16*smoothstep(.2,.85,-t.y));
    float relief=impact(t,4.3)+.72*impact(t+1.,10.)+.47*impact(t,22.);
    vec2 v=radial-vec2(-.18,-.56);
    float r=length(v);
    float jets=noise2(v/max(r,.005)*49.);
    float ejecta=exp(-r*2.7)*(.047+(.15+.38*rock)*smoothstep(.57,.95,jets))+.21*bell((r-.044)*89.)-.19*disk(r-.034);
    float stone=.54+.69*(rock-.5)-.24*basalt+relief*(.76-.48*basalt)+ejecta;
    return max(.03,stone)*(.068+1.55*max(0.,dot(n,normalize(vec3(-.54,.34,.84)))));
}
vec3 printArt(vec2 p,float flip){
    float r=length(p);
    vec2 dir=p/max(r,.0001);
    float a=atan(p.y,p.x+1e-7);
    float gas=cloud(rot(-.48)*p*vec2(4.,13.)+6.);
    vec3 sky=vec3(.032,.059,.123)+vec3(.095,.25,.39)*sq(gas)*(.4+bell((p.y-.51*p.x)*6.));
    vec2 grid=p*41.;
    ivec2 id=ivec2(floor(grid));
    float star=hashCell(id);
    vec2 delta=fract(grid)-.5+.63*(vec2(hashCell(id+71),hashCell(id+29))-.5);
    sky+=vec3(1.,.89,.76)*smoothstep(.68,1.,star)*bell(length(delta)/(.032+.047*star));
    float limb=r-.2;
    if(limb<px){
        vec3 n=vec3(p/.2,sqrt(max(0.,1.-sq(r/.2))));
        float albedo=moon(n);
        vec3 rock=vec3(1.,.949,.84)*albedo;
        sky=mix(sky,mix(rock,vec3(.03,.032,.056)+albedo*.011,flip),disk(limb));
    }
    float rays=cloud(dir*vec2(24.,39.)+r*4.);
    float glow=exp(-max(limb,0.)*(18.+58.*(1.-rays)))*(.2+1.2*rays);
    sky+=flip*(vec3(1.,.43,.104)*glow*smoothstep(-.002,.001,limb)+vec3(1.,.86,.58)*bell(limb/.0038)*(1.05+.55*rays));
    // Brass ink ephemeris around both images.
    float arc=outline(r-.264,.00055)+outline(r-.259,.00034);
    float tick=abs(fract(a/TAU*120.+.5)-.5);
    arc+=disk(tick*.0136-.00056)*disk(abs(r-.251)-mix(.003,.007,step(.98,cos(a*24.))));
    vec2 q=abs(p)-vec2(.35,0.);
    float m=length(q);
    arc+=outline(m-.047,.0009)+outline(m-.056,.0004);
    arc+=disk(m-.032)*smoothstep(-px,px,sign(p.x)*q.x+.58*sqrt(max(0.,sq(.032)-sq(q.y))));
    arc+=outline(q.x,.00045)*disk(abs(abs(q.y)-.155)-.087);
    vec2 k=abs(vec2(q.x,abs(q.y)-.202));
    arc+=disk(k.x+.4*k.y-.010);
    arc+=outline(max(abs(p.x)-.435,abs(p.y)-.283),.0007);
    return mix(sky,vec3(.97,.747,.417)*(.78+.32*bell((p.x+.57*p.y+.19)*6.)+.16*bell((p.x-p.y-.25)*8.)),clamp(arc,0.,1.)*.89);
}
vec3 surface(vec2 p){
    float grain=noise2(p*460.);
    float slate=cloud(p*6.)+.37*(grain-.5)+.19*noise2(rot(.32)*p*vec2(70.,650.));
    vec2 lamp=uLightMode==2?vec2(-.78,-.24):uLightMode==3?vec2(.16,.74):vec2(-.55,.38);
    float lit=bell(length(p-lamp)*.92);
    vec3 c=mix(vec3(.119,.129,.15),vec3(.51,.475,.435),lit)*(.68+.5*slate);
    float d=edge(p);
    float shadow=edge(p+lamp*(uLightMode==2?.066:.027));
    return c*(.46+.54*smoothstep(-.023,.021,shadow))*(.31+.69*smoothstep(-.002,.023,d));
}
vec3 studio(vec3 r){
    if(uLightMode==2)return vec3(.11,.13,.18)+vec3(2.,1.65,1.25)*bell((r.x+.81)/.13);
    if(uLightMode==3)return vec3(.13,.16,.21)+vec3(1.46,1.77,2.)*bell((r.y-.56)/.085);
    float strip=bell((r.x+.56)/.18)*smoothstep(.31,.74,r.y+.22*r.x);
    float side=bell((r.x-.84)/.13)*smoothstep(.28,.43,r.y);
    float panel=bell((r.y+.24*r.x-.65)/.105);
    return vec3(.08,.107,.15)+vec3(.8,.92,1.)*(strip*2.+panel*.9)+side*vec3(1.4,1.13,.82);
}
vec3 render(vec3 eye,vec3 rd){
    vec3 slope=rd/(-rd.z);
    vec2 ground=eye.xy+slope.xy*eye.z;
    float valley=B+H-R+sqrt(R*R-.25*P*P);
    vec2 base=ground-slope.xy*valley;
    float cx=(floor(base.x/P)+.5)*P;
    vec2 o=vec2(base.x-cx,valley-B-H+R);
    vec2 v=vec2(-slope.x,1.);
    float h=(R*R-dot(o,o))/(dot(o,v)+sqrt(max(0.,sq(dot(o,v))+dot(v,v)*(R*R-dot(o,o)))));
    vec2 q=base-slope.xy*h;
    float d=edge(q);
    if(d>0.){
        if(edge(ground)>0.)return surface(ground);
        float lo=0.,hi=valley+h;
        for(int j=0;j<10;j++){
            float z=.5*(lo+hi);
            if(edge(ground-slope.xy*z)>0.)hi=z;else lo=z;
        }
        vec2 wall=ground-slope.xy*lo;
        vec2 n=normalize(wall-clamp(wall,-S+.026,S-.026));
        float glint=bell((n.x+.56)/.19)+.54*bell((n.x-.84)/.11);
        float flutes=cos(TAU*wall.x/P);
        return mix(vec3(.067,.074,.09),vec3(.22,.34,.41)*(.72+.37*lo/valley+.09*flutes)+.45*glint+.23*bell((lo-.003)/.00065)+.18*bell((lo-valley)/.0014),smoothstep(B-.0005,B+.0005,lo));
    }
    vec3 normal=vec3(q.x-cx,0.,o.y+h)/R;
    vec3 ray=refract(rd,normal,1./1.57);
    vec2 uv=q-ray.xy*((valley+h-B)/ray.z);
    // Finite conjugate correction for the central row.
    float phase=uv.x/(P*1.003815)-.5;
    float flip=smoothstep(-.87,.87,-sin(TAU*phase));
    // Continuous registered overprint for the foil and star field.
    vec3 ink=printArt(vec2(mix(q.x,uv.x,.12*(1.-smoothstep(.20,.23,length(q)))),uv.y),flip);
    float clear=smoothstep(.448,.450,abs(uv.x));
    ink=mix(ink,surface(uv)*.64+vec3(.18,.23,.25)+.085*cos(TAU*q.x/P),clear);
    vec3 reflected=studio(reflect(rd,normal));
    float f=.047+.953*pow(max(0.,1.+dot(rd,normal)),5.);
    vec3 c=sqrt(mix(ink*ink,reflected*reflected,f));
    c+=.034*bell((abs(q.x-cx)/P-.5)/.061);
    return mix(c,vec3(.66,.76,.77)+.14*reflected,.79*smoothstep(-.0018,0.,d));
}
void main(){
    float phase=TAU*fract(uTime/3.);
    // The alternate control advances the inspection by half a cycle.
    float travel=cos(phase-.8*TAU+3.14159265*uOpen);
    vec3 eye=vec3(.27*travel,-1.05,2.1);
    vec3 f=normalize(vec3(0.,0.,.015)-eye);
    vec3 x=normalize(cross(f,vec3(0.,1.,0.))),y=cross(x,f);
    float span=(uCamMode==1?.355:.923)*max(1.,1.31*uResolution.y/uResolution.x);
    px=span/uResolution.y;
    vec3 col=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 sub=vec2(i,(i*3+1)%4)*.25-.375;
        vec2 p=rot(.188)*(gl_FragCoord.xy+sub-.5*uResolution)*px;
        col+=render(eye,normalize(length(eye)*f+x*p.x+y*p.y));
    }
    col*=.25;
    vec3 excess=max(col-.73,0.);
    col=min(col,.73)+.265*(1.-exp(-excess/.265));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1.);
}
