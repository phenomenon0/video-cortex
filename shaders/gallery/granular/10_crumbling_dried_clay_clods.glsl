#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
// Crumbling dried clay clods | desiccation under travelling raking light
// Hoskins hashes, Quilez smooth intersection and tetrahedral normals,
// Narkowicz filmic curve. See THIRD_PARTY_NOTICES.md and
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-granular-lib-10-crumbling-dried-clay-clods
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

vec3 hash33(vec3 p3) {
    p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yxx) * p3.zyx);
}

float noise3(vec3 x) {
    vec3 i = floor(x);
    vec3 f = fract(x);
    f = f * f * (3.0 - 2.0 * f);

    float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));

    float nx00 = mix(n000, n100, f.x);
    float nx10 = mix(n010, n110, f.x);
    float nx01 = mix(n001, n101, f.x);
    float nx11 = mix(n011, n111, f.x);

    float nxy0 = mix(nx00, nx10, f.y);
    float nxy1 = mix(nx01, nx11, f.y);
    return mix(nxy0, nxy1, f.z);
}

float sat(float x){return clamp(x,0.,1.);}
float n(vec3 p){return noise3(p)-.5;}
float join(float a,float b,float w){
    float h=max(0.,w-abs(a-b));return max(a,b)+.25*h*h/w;
}
const vec3 centers[7]=vec3[7](
 vec3(-.66,.58,-.21),vec3(.04,.68,-.32),vec3(.86,.42,-.18),
 vec3(-.66,.23,.57),vec3(.24,.36,.40),vec3(.83,.135,.50),vec3(-1.05,.22,.19));
float crust(vec3 p,out float edge){
    vec3 q=p;
    q.xz+=vec2(.14*p.z-.15*p.y,.17*p.x+.08*p.y)
         +.11*vec2(n(p*4.),n(p*4.+15.))+.035*vec2(n(p*14.),n(p*14.+9.));
    float a=20.,b=20.;
    vec3 c=centers[0];
    for(int i=0;i<7;i++){
        vec2 v=q.xz-centers[i].xz;
        float r=dot(v,v);
        if(r<a){b=a;a=r;c=centers[i];}else b=min(b,r);
    }
    float gap=.031+.038*p.y+.022*smoothstep(.2,.54,q.z)+.069*smoothstep(0.,1.,uOpen);
    edge=(b-a)*.65-gap;
    vec2 v=q.xz-c.xz;
    float side=max(max(abs(q.x)-1.08,abs(q.z)-.69),
      max(abs(.64*q.x+.8*q.z)-.89,abs(.58*q.x-.84*q.z)-.79));
    side=max(side,-edge);
    side=max(side,length(v*vec2(1.,1.16))-(.31+.44*c.y)+.096*n(p*7.));
    side+=.10*max(0.,.28-c.y)+.11*max(0.,p.y-.23);
    float top=c.y+dot(v,vec2(.24*sin(c.x*13.),-.14))+.14*a+.034*n(6.*p);
    float d=join(side,p.y-top,.036);
    d=join(d,-p.y-.004,.037);
    return d+smoothstep(.0,.04,p.y)*(.016*n(p*22.)+.006*n(p*61.));
}
// Two nearest rows and columns suffice for fragments with radius < half a cell.
float chips(vec3 p,float s,float seed){
    vec2 uv=p.xz/s+seed;
    float best=1.;
    for(int i=0;i<4;i++){
        vec2 id=floor(uv-.5)+vec2(i%2,i/2);
        vec3 h=hash33(vec3(id,seed));
        vec2 center=id+.5+(h.xy-.5)*.67;
        vec2 w=(center-seed)*s;
        float density=1.-smoothstep(.94,1.67,length(w*vec2(.86,1.18))+.31*n(vec3(w*4.,1.)));
        float r=.30*h.z*h.z*density;
        if(r*s<.0016)continue;
        vec2 v=uv-center;
        float y=p.y/s;
        float angle=h.x*18.;
        v=mat2(cos(angle),sin(angle),-sin(angle),cos(angle))*v;
        v.x*=1.+.85*h.y;
        float d=max(max(abs(v.x),abs(v.y)),max(abs(v.x+.65*v.y),abs(v.y-.83*v.x))*.84);
        d=max(d+.38*y,y*(.93+h.y)+.38*v.x);
        best=min(best,d-r);
    }
    return max(best,p.y/s-.41)*s;
}
float field(vec3 p){
    float bound=length(p-vec3(0,.3,0))-1.5;
    float e,d=bound>.04?bound:crust(p,e);
    if(p.y<.22 && length(p.xz)<2.28){
        d=min(d,chips(p,.39,4.2));
        d=min(d,p.y<.077?chips(p,.147,1.6):p.y-.061);
        d=min(d,p.y<.029?chips(p,.051,8.1):p.y-.021);
    }else if(p.y>=.22)d=min(d,p.y-.18);
    return d;
}
float stone(vec3 p){
    return field(p)+.003*n(p*112.)+.0015*n(p*245.)+.00064*n(p*511.);
}
vec3 normalAt(vec3 p){
    const vec2 k=vec2(1,-1);
    float e=uCamMode==1?.0009:.0016;
    return normalize(k.xyy*stone(p+k.xyy*e)+k.yyx*stone(p+k.yyx*e)
          +k.yxy*stone(p+k.yxy*e)+k.xxx*stone(p+k.xxx*e));
}
// The tracing bounds are not geometry. Use actual clearance for visibility.
float clearance(vec3 p,float range){
    float e,d=crust(p,e);
    if(p.y<.18 && range<.32){
        d=min(d,chips(p,.39,4.2)+max(0.,range-.16));
        if(p.y<.067)d=min(d,chips(p,.147,1.6)+max(0.,range-.06));
        if(p.y<.024)d=min(d,chips(p,.051,8.1)+max(0.,range-.025));
    }
    return d;
}
float shadow(vec3 p,vec3 l){
    float t=.009,s=1.;
    for(int i=0;i<52;i++){
        vec3 q=p+t*l;
        if(q.y>.94||t>2.6)break;
        float h=clearance(q,t);
        s=min(s,10.*h/t);
        if(s<.005)return 0.;
        t+=max(h*.7,.006);
    }
    return smoothstep(0.,1.,s);
}
float seams(vec3 p){
    vec3 q=p*3.4+.16*vec3(n(p*8.),n(p*9.+7.),n(p*8.+15.))+.046*n(p*32.);
    vec3 id=floor(q);
    float a=9.,b=9.;
    for(int z=-1;z<=1;z++)for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){
        vec3 g=vec3(x,y,z);
        vec3 r=g+.12+.76*hash33(g+id)-fract(q);
        float d=dot(r,r);
        b=min(b,max(a,d));a=min(a,d);
    }
    return (b-a);
}
vec3 render(vec2 coord){
    vec2 uv=(coord-.5*uResolution)/uResolution.y;
    bool macro=uCamMode==1;
    vec3 target=macro?vec3(-.08,.42,.03):vec3(0,.24,0);
    vec3 eye=normalize(vec3(.43,.59,1.));
    vec3 right=normalize(cross(vec3(0,1,0),eye));
    vec3 ro=target+eye*(macro?1.86:4.85);
    vec3 rd=normalize(-eye*1.89+uv.x*right+uv.y*cross(eye,right));
    float end=-ro.y/rd.y,t=max(0.,(.94-ro.y)/rd.y),prev=t;
    for(int i=0;i<160;i++){
        if(t>=end)break;
        float d=field(ro+rd*t);
        if(d<.00038){
            if(d<0.)for(int j=0;j<5;j++){
                float mid=.5*(prev+t);
                if(field(ro+rd*mid)<0.)t=mid;else prev=mid;
            }
            break;
        }
        prev=t;t+=d*.52;
    }
    vec3 p=ro+min(t,end)*rd;
    bool ground=t>=end;
    vec3 N=ground?vec3(0,1,0):normalAt(p);
    float age=6.2831853*fract(uTime/3.);
    float angle=1.32+1.02*sin(age-1.);
    vec3 L=normalize(vec3(-sin(angle),.78+.26*cos(age-1.),cos(angle)));
    if(uLightMode==2)L=normalize(vec3(.95,.29,.38+.55*sin(age)));
    if(uLightMode==3)L=normalize(vec3(.23+.62*sin(age),.58,-1.));
    float ao=1.;
    for(int j=1;j<=5;j++){
        float h=.016*float(j*j);
        vec3 q=p+h*N;
        ao-=.19*sat(1.-min(q.y,clearance(q,h))/h);
    }
    float sh=shadow(p+.004*N,L);
    float grit=n(p*172.)+.57*n(p*361.)+.36*n(p*752.);
    float rust=n(p*4.)+.55*n(p*15.)+.26*n(p*53.);
    vec3 base;
    if(ground){
        float radius=length(p.xz*vec2(.81,1.11));
        float powder=1.-smoothstep(.62,1.47,radius+.55*rust+.33*grit);
        base=mix(vec3(.061,.073,.081),vec3(.38,.184,.079),powder*(.52+.35*powder));
        base*=1.+.22*rust+.26*grit;
    }else{
        float edge;float d=crust(p,edge);
        float skin=smoothstep(.28,.87,N.y*.52+p.y*.72+.46*rust+.12);
        skin*=.55+.45*smoothstep(.0,.095,edge);
        base=mix(vec3(.30,.118,.056),vec3(.55,.308,.161),skin);
        float fissure=seams(p);
        float fade=smoothstep(-.30,.19,rust+.12*grit);
        float split=(1.-smoothstep(.008,.043,fissure))*fade;
        if(fissure<.09){
            vec3 h=vec3(.0015,0.,0.);
            vec3 slope=vec3(seams(p+h.xyy),seams(p+h.yxy),seams(p+h.yyx))-fissure;
            N=normalize(N-slope*42.*fade*(1.-smoothstep(.01,.085,fissure)));
        }
        base*=1.-.84*split;
        base*=1.+.36*rust+.41*grit;
        base+=vec3(.32,.24,.12)*smoothstep(.41,.61,grit);
    }
    vec3 fill=mix(vec3(.29,.185,.121),vec3(.31,.35,.42),N.y*.5+.5)*ao*ao;
    vec3 key=vec3(1.22,1.08,.93)*max(0.,dot(N,L))*sh;
    vec3 col=base*(fill+key*(.56+.44*ao)+.024);
    col*=1.-.28*dot(uv,uv);
    col=clamp((col*(2.51*col+.03))/(col*(2.43*col+.59)+.14),0.,1.);
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    return pow(col,vec3(.454545));
}

void main(){
    vec2 offset=vec2(.237,.173);
    fragColor=vec4(.5*(render(gl_FragCoord.xy-offset)+render(gl_FragCoord.xy+offset)),1.);
}
