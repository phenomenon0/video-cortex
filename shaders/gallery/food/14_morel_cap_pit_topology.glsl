#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
// ============================================================================
// 14_morel_cap_pit_topology.glsl
// Wild True Morel (Morchella esculenta / elata) Cap Pit Topology:
// Deeply Sculpted 3D Anastomosing Honeycomb Reticulum of Sinuous Pale-Buff
// Sterile Ridges, Vertically Elongated Concave Hymenial Pits (Alveoli),
// Secondary Cross-Septa, Mealy Furfuraceous Fluted Ivory Stipe, and Companion
// Longitudinal Cutaway Exposing the True Continuous Hollow Chamber
// ============================================================================

const float PI       = 3.14159265359;
const float TAU      = 6.28318530718;
// ----------------------------------------------------------------------------
// Hash & Procedural Noise (Hoskins hash-without-sine)
// ----------------------------------------------------------------------------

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

float vnoise(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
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

    return mix(mix(nx00, nx10, f.y), mix(nx01, nx11, f.y), f.z);
}

// Quilez smooth union, Voronoi and tetrahedral normals. Narkowicz ACES fit.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-food-lib-14-morel-cap-pit-topology
float sm(float a,float b,float k){
    float x=max(k-abs(a-b),0.);
    return min(a,b)-.25*x*x/k;
}
float mx(float a,float b,float k){return -sm(-a,-b,k);}
float n(vec3 p){return vnoise(p)-.5;}
float sq(float a){return a*a;}
mat2 turn(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
// Project the developing reticulum onto a common growth surface so walls
// stay connected from the floor of each pit to the edge of the cap.
float seams(vec3 p){
    vec3 c=floor(p),f=p-c;
    float a=10.,b=10.,third=10.;
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++)for(int k=-1;k<=1;k++){
        vec3 g=vec3(i,j,k);
        vec3 r=g+.09+.82*hash33(c+g)-f;
        float d=dot(r,r);
        third=min(third,max(d,b)); b=min(b,max(d,a)); a=min(a,d);
    }
    return sm(sqrt(b),sqrt(third),.16)-sqrt(a);
}
vec3 specimen(vec3 p,bool halfCut){
    if(!halfCut)return p-vec3(-.31,0.,-.035);
    p-=vec3(-.007,.143,.33);
    p.xz=turn(.73)*p.xz;
    p.xy=turn(-.176)*p.xy;
    return vec3(p.z,p.x,p.y)/.83;
}
// d, cap fraction, height above hymenium, exposed flesh
vec4 body(vec3 p,bool halfCut){
    vec3 q=specimen(p,halfCut);
    float scale=halfCut?.83:1.;
    float bound=length(vec2(length(q.xz),q.y-clamp(q.y,.16,.88)))-.36;
    if(bound>.42)return vec4((bound+.035)*scale,0,0,0);
    float cut=q.z-(halfCut?0.:.37*(1.-clamp(uOpen,0.,1.)));

    float y=q.y;
    q.x-=.037*sin(5.1*y)+.013*sin(9.*y);
    q.z+=.012*sin(7.*y);
    vec3 s=q+(halfCut?vec3(4,1,6):vec3(0));
    float a=atan(q.z,q.x+1.e-8)+.43*n(s*8.);
    float r=length(q.xz);
    float flute=.012*cos(5.*a+.7)+.008*sin(8.*a+5.*y)+.004*cos(13.*a);
    float stem=r-.113-.042*exp(-sq(y/.106))-.018*exp(-sq((y-.38)/.09))
              -flute*(1.-.66*smoothstep(.04,.38,y))-.013*n(s*vec3(26,7,26));
    stem=mx(stem,y-.48,.024);
    vec3 h=vec3(q.x,(y-.706)*.64,q.z);
    h.xz*=1.+.78*(y-.663);
    float radius=length(h);
    float cap=radius-.211-.035*n(s*5.2)-.013*n(s*14.);
    float base=sm(stem,cap,.043);
    float outside=base;
    float height=0.;
    if(cap<.32 && cap>-.07 && y>.16){
        vec3 u=h*(.237/max(radius,.001));
        if(halfCut)u+=vec3(2,3,1);
        vec3 w=vec3(n(u*12.),n(u*13.+3.),n(u*12.+7.));
        vec3 v=vec3(n(u*32.),n(u*31.+4.),n(u*33.+7.));
        float gap=seams((u+.066*w+.020*v+.005*vec3(n(u*80.),n(u*80.+1.),n(u*80.+2.)))*vec3(14.2,10.7,14.2)+1.5);
        float crest=.040+.033*n(s*11.+1.)+.016*n(s*42.)+.006*n(s*92.);
        float rib=seams((u+.044*w+.021*v)*vec3(16.,24.,16.));
        outside=sm(base,mx(.032*rib-.002,cap-.012-.011*n(u*22.),.008),.01);
        float side=.041*gap-.0047-.005*n(s*25.)+.102*(cap-crest)+.0025*n(s*86.);
        float wall=mx(side,cap-crest,.013);
        outside=sm(outside,wall,.017);
        height=smoothstep(.001,.048,cap);
    }
    float chamber=base+.032+.008*n(s*23.);
    float shell=mx(outside,-chamber,.004);
    float d=mx(mx(shell,cut,.003),-y,.005);
    float flesh=smoothstep(-.005,.003,max(max(-chamber,cut),-y)-outside);
    // Small flattened areas where the cut half bears against the board.
    if(halfCut)d=mx(d,-p.y/scale,.003);
    return vec4(d*scale,smoothstep(-.02,.025,stem-cap),height,flesh);
}
vec4 scene(vec3 p){
    vec4 a=body(p,false),b=body(p,true);
    return a.x<b.x?a:b;
}
float dist(vec3 p){return scene(p).x;}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);
    float e=uCamMode==1?.00042:.00085;
    return normalize(k.xyy*dist(p+e*k.xyy)+k.yyx*dist(p+e*k.yyx)
                    +k.yxy*dist(p+e*k.yxy)+k.xxx*dist(p+e*k.xxx));
}
float shadow(vec3 p,vec3 L){
    float t=.003,s=1.;
    for(int i=0;i<42;i++){
        float h=dist(p+L*t);
        s=min(s,6.*h/t);
        if(s<.01||t>1.65)break;
        t+=max(.003,h*.49);
    }
    return clamp(s,0.,1.);
}
vec3 film(vec3 c){
    return pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.45455));
}
vec3 render(vec2 uv){
    float phase=TAU*(fract(uTime/3.)-.4);
    bool close=uCamMode==1;
    float az=.153*sin(phase),el=(close?.14:.46)+.083*cos(phase);
    vec3 V=vec3(sin(az)*cos(el),sin(el),cos(az)*cos(el));
    vec3 X=vec3(cos(az),0,-sin(az));
    vec3 target=close?vec3(-.31,.69,.11):vec3(.026,.472,.0);
    vec3 ro=target+(close?.454:1.385)*(uv.x*X+uv.y*cross(V,X))+1.52*V;
    float floorT=ro.y/V.y,t=.56,prev=t;
    bool hit=false;
    for(int i=0;i<210;i++){
        if(t>min(floorT,2.4))break;
        float d=dist(ro-V*t);
        if(d<.00016){
            if(d<0.)for(int b=0;b<5;b++){
                float m=.5*(prev+t);
                if(dist(ro-V*m)<0.)t=m;else prev=m;
            }
            hit=true;break;
        }
        prev=t;t+=d*.48;
    }
    vec3 p=ro-V*(hit?t:floorT);
    vec3 N=hit?normalAt(p):vec3(0,1,0);
    vec3 L=normalize(uLightMode==3?vec3(.26,.51,-.9):uLightMode==2?vec3(-1,.21,.15):vec3(-.66,.83,.36));
    float sh=shadow(p+.002*N,L);
    float ao=1.;
    for(int i=0;i<4;i++){
        float h=.008*exp2(float(i)*1.42);
        ao*=.55+.45*clamp(min(dist(p+N*h),p.y+N.y*h)/h,0.,1.);
    }
    vec3 color;
    if(hit){
        vec4 m=scene(p);
        float cap=m.y*(1.-m.w);
        float speck=n(p*341.),grain=n(p*116.),tint=n(p*14.)+.5*n(p*38.);
        float dust=n(p*639.)+.48*n(p*1021.);
        float meal=smoothstep(.155,.45,grain+.45*speck);
        float stain=n(p*vec3(75,18,75))+.35*n(p*255.);
        float bloom=n(p*47.)+.55*n(p*94.)+.28*n(p*190.);
        vec3 skin=mix(vec3(.143,.064,.029),vec3(.52,.335,.168),m.z);
        skin=mix(skin,vec3(.18,.086,.032),.65*m.z*smoothstep(.11,.48,bloom));
        skin*=1.+.75*tint+.35*grain+.33*speck+.29*dust;
        skin+=vec3(.076,.052,.033)*smoothstep(.23,.53,dust+.26*grain);
        vec3 pulp=mix(vec3(.53,.34,.17),vec3(.76,.65,.45),smoothstep(.0,.15,p.y)+.12*tint);
        pulp*=1.+.28*grain+.32*speck+.21*meal+.23*stain;
        vec3 alb=mix(pulp,skin,cap);
        N=normalize(N+.17*vec3(dust,n(p*713.+3.),n(p*652.+5.))+(.33+.23*meal+.13*cap)*vec3(speck,n(p*202.+2.),n(p*210.+5.)));
        float key=max(0.,(dot(N,L)+.19)/1.19);
        float rim=max(0.,dot(N,normalize(vec3(.75,.6,-.72))));
        float gloss=pow(max(dot(N,normalize(L+V)),0.),23.);
        vec3 fill=vec3(.184,.198,.23)*(.79+.33*N.y)+vec3(.09,.05,.022)*max(-N.y,0.);
        color=alb*(fill*ao+vec3(1.2,1.05,.86)*key*(sh*.89+.11)*(.36+.64*ao)
                  +vec3(.79,.64,.43)*rim*ao*ao);
        color+=.055*gloss*sh+.031*ao*sq(1.-max(0.,dot(V,N)));
    }else{
        vec3 u=vec3(turn(.26)*p.xz,2.);
        u.y+=.043*n(u*3.)+.008*n(u*11.);
        float wood=n(u*vec3(2,24,1))+.6*n(u*vec3(6,103,1))+.4*n(u*vec3(32,385,1));
        // Split and diffuse reflections along the open grain of the board.
        float fade=1.-smoothstep(.16,1.22,-p.z);
        float pore=smoothstep(.16,.46,n(u*vec3(44,328,1))+.22*n(u*122.));
        float fiber=n(u*vec3(22,181,1))+.56*n(u*vec3(126,387,1));
        float sheen=exp(-3.*sq(p.x+.52)-1.8*sq(p.z+.41));
        vec3 walnut=vec3(.076,.041,.024)*(1.+fade*(.62*wood+.38*fiber-.37*pore));
        color=(walnut+vec3(.043,.045,.046)*sheen*(1.+.38*wood))*(.25+.75*sh)*ao*ao;
        color=mix(color,vec3(.019,.028,.028),smoothstep(.15,1.85,-p.z));
    }
    return film(.004+color*(1.-.4*dot(uv,uv)));
}
void main(){
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec3 col=.5*(render(uv+vec2(.21,.26)/uResolution.y)+render(uv-vec2(.21,.26)/uResolution.y));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1.);
}
