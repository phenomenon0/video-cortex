#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI = 3.14159265359;
const float TAN_34 = 0.6745085; // tan(34 deg) critical angle of repose for dry quartz sand

// -----------------------------------------------------------------------------
// Deterministic Hashes & Value Noise
// -----------------------------------------------------------------------------
float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

vec3 hash33(vec3 p3) {
    p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yxx) * p3.zyx);
}

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 rot = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * vnoise2(p);
        p = rot * p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

// -----------------------------------------------------------------------------
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}
// Dry sand avalanche and repose | granular/lib/01_dry_sand_avalanche_and_repose
// Original study credits: github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-granular-lib-01-dry-sand-avalanche-and-repose
// Hash: David Hoskins. Quadratic blend: Inigo Quilez. Filmic curve: Krzysztof Narkowicz.
// Cellular model after Voronoi / Worley. See THIRD_PARTY_NOTICES.md.
float sq(float a){return a*a;}
float bell(float a){return exp(-a*a);}
float sat(float a){return clamp(a,0.,1.);}
float phase, breach;
vec3 fronts, ages;
void setup(){
    phase=fract(uTime/3.);
    breach=smoothstep(0.,1.,uOpen);
    ages=fract(vec3(phase)+vec3(.91,.55,.21));
    fronts=.035+1.51*smoothstep(vec3(.02),vec3(.59),ages);
}
// x elevation, y moving layer, z chute index, w freshly sorted deposit
vec4 pile(vec2 p){
    float r=length(p);
    vec2 d=p/max(.035,r);
    float crest=length(p-vec2(-.081,-.027)*sat(dot(p,vec2(-11.11,-3.7))));
    float h=.889-TAN_34*sqrt(sq(crest)+.00055);
    if(r>1.85)return vec4(h,0,0,0);
    float ridge=vnoise2(d*3.7+p*.8)-.5;
    float channels=vnoise2(d*11.+p*1.8)-.5;
    h+=smoothstep(.04,1.,r)*(.067*ridge+.026*channels+.03*d.x);
    h+=.024*(vnoise2(p*5.)-.5)+.008*(vnoise2(p*21.)-.5);
    h+=.06*smoothstep(.95,1.5,r);
    vec4 result=vec4(h,0,0,0);
    if(p.y<-.85)return result;
    for(int i=0;i<3;i++){
        vec2 axis=i==0?vec2(.35,.937):i==1?vec2(-.515,.857):vec2(.846,.533);
        float a=ages[i], f=fronts[i];
        float along=dot(p,axis);
        float side=dot(p,vec2(axis.y,-axis.x))+.052*ridge+.022*channels;
        float w=.052+.19*r+(i==0?.15*breach*r:0.);
        float x=side/w;
        float onset=smoothstep(0.,.09,a);
        float lane=(1.-smoothstep(.54,1.12,abs(x)))*smoothstep(.015,.15,along);
        float s=r+.126*x*x+.067*channels+.037*ridge+.038*bell((x+.19)/.22);
        float run=f-s;
        float body=onset*lane*smoothstep(-.03,.05,run)*(1.-smoothstep(.07,.52,run));
        float moving=body*(1.-smoothstep(.47,.68,a));
        float head=onset*lane*bell((run-.025)/.056)*(1.-smoothstep(.48,.8,a));
        float bank=bell((abs(x)-.93)/.17)*smoothstep(.1,.5,along)*(1.-smoothstep(1.,1.43,r));
        float cut=smoothstep(.02,.21,r)*(1.-smoothstep(.26,.87,r));
        float dump=smoothstep(.48,1.25,r)*(1.-smoothstep(1.34,1.6,r));
        float fresh=onset*smoothstep(-.06,.04,run)*(1.-smoothstep(.58,.99,a));
        result.x+=.014*bank+(.031*head+.016*moving)*(1.-.65*smoothstep(1.22,1.48,r))+lane*(.018*fresh+(i==0?.05*breach:0.))*(dump-1.5*cut);
        if(moving>result.y)result.yz=vec2(moving,float(i));
        result.w=max(result.w,lane*fresh);
    }
    return result;
}
float shadow(vec3 p,vec3 l){
    float t=.012,vis=1.;
    for(int i=0;i<32;i++){
        vec3 q=p+t*l;
        float gap=q.y-pile(q.xz).x;
        vis=min(vis,9.*gap/t);
        if(vis<0.||q.y>1.||t>4.)break;
        t+=max(.016,.69*gap);
    }
    return sat(vis);
}
// nearest two grain surfaces
vec4 grains(vec2 p){
    vec2 c=floor(p),f=p-c,b=vec2(0);
    float m=5.,n=5.,id=0.;
    for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){
        vec2 j=vec2(x,y);
        vec2 offset=f-j-.07-.86*hash22(c+j);
        float dist=dot(offset,offset);
        if(dist<m){n=m;m=dist;b=offset;id=hash12(c+j+37.);}
        else n=min(n,dist);
    }
    return vec4(b,sqrt(n)-sqrt(m),id);
}
vec3 render(vec2 uv){
    bool macro=uCamMode==1;
    vec3 eye=macro?vec3(.63,1.24,2.25):vec3(.85,2.09,4.65);
    vec3 aim=macro?vec3(.16,.58,.51):vec3(-.056,.273,0.);
    vec3 z=normalize(aim-eye),x=normalize(cross(z,vec3(0,1,0))),y=cross(x,z);
    vec3 ray=normalize((macro?2.04:1.85)*z+x*uv.x+y*uv.y);
    float floorT=-eye.y/min(-.0001,ray.y),t=(.98-eye.y)/ray.y;
    for(int i=0;i<95;i++){
        vec3 q=eye+t*ray;
        float gap=q.y-pile(q.xz).x;
        if(gap<.00009||t>=floorT)break;
        t+=.53*gap;
    }
    t=min(t,floorT);
    vec3 p=eye+ray*t;
    vec4 info=pile(p.xz);
    vec3 l=normalize(vec3(-.96,.57,-.27));
    if(uLightMode==2)l=normalize(vec3(-1.,.19,.14));
    if(uLightMode==3)l=normalize(vec3(.38,.59,-1.));
    float r=length(p.xz);
    float sh=shadow(p+vec3(0,.004,0),l);
    float scatter=exp(min(0.,info.x*18.))*(.12+1.65*fbm2(p.xz*9.));
    vec4 g=grains(p.xz*131.);
    bool floorHit=t>=floorT;
    float rad=.19+.32*g.w;
    float cover=floorHit?sat((rad-length(g.xy))*4.+.5)*sat(scatter*3.-hash12(floor(p.xz*131.-g.xy)+6.)*2.):1.;
    vec3 n=vec3(0,1,0);
    if(!floorHit){
        vec2 e=vec2(.004,0.);
        n=normalize(vec3(pile(p.xz-e).x-pile(p.xz+e).x,.008,pile(p.xz-e.yx).x-pile(p.xz+e.yx).x));

    }
    // Translate the mobile skin along each chute without contracting the grain lattice.
    int j=int(info.z);
    vec2 axis=j==0?vec2(.35,.937):j==1?vec2(-.515,.857):vec2(.846,.533);
    vec2 bed=p.xz*vec2(1.,1.19);
    vec2 flow=bed-axis*fronts[j]*.84;
    mat2 turn=mat2(.8,.6,-.6,.8);
    if(!floorHit){
        g=grains(turn*bed*187.+vec2(vnoise2(bed*72.),vnoise2(bed*69.+7.)));
        if(info.y>.001)g=mix(g,grains(turn*flow*187.),info.y);
    }
    vec4 fine=grains(bed*374.+13.);
    if(info.y>.001)fine=mix(fine,grains(flow*374.+13.),info.y);
    float stone=fbm2(p.xz*vec2(4.,5.));
    vec3 bench=vec3(.019,.029,.039)*(.47+.77*stone+.29*vnoise2(p.xz*140.))*(.36+sh)*(.42+.58*exp(-.3*r*r));
    bench*=1.-.52*scatter;
    float mineral=g.w;
    vec3 base=mix(vec3(.52,.24,.096),vec3(.91,.59,.264),mineral);
    if(mineral<.023)base*=.43;
    if(mineral>.945)base=vec3(.94,.79,.56);
    if(!floorHit)g.xy=g.xy*turn;
    vec3 gn=normalize(n+vec3(g.x,0,g.y)*.67);
    gn=normalize(gn+vec3(fine.x,0.,fine.y)*.38);
    base*=.81+.24*fine.w+.12*smoothstep(.0,.21,fine.z);
    float key=max(0.,dot(gn,l));
    float glint=pow(max(0.,dot(gn,normalize(l-ray))),125.)*smoothstep(.54,1.,mineral);
    vec3 light=vec3(1.25,1.11,.94)*sh*key+vec3(.123,.141,.189)*(.62+.38*n.y);
    float ao=.52+.48*smoothstep(0.,.29,g.z);
    vec3 sand=base*light*ao*(1.+.18*info.w+.29*info.y)+sh*glint;
    if(floorHit)sand*=.48+.54*scatter;
    vec3 col=mix(bench,sand,cover);
    // Free fall with increasing speed. Project onto a plane through the feed axis.
    float tf=-dot(eye.xz,ray.xz)/dot(ray.xz,ray.xz);
    vec3 q=eye+tf*ray;
    if(tf<t&&q.y>.85&&length(q.xz)<.1){
        float s=dot(q,x);
        float travel=sqrt(max(.001,2.65-q.y));
        float pulse=6.283185*(travel*4.-phase*13.);
        float spread=.011+.0019*sin(pulse)+.002*cos(pulse*2.);
        s+=.0023*sin(6.283185*(travel*1.3-phase*4.));
        for(int i=0;i<5;i++){
            float k=float(i);
            float period=418.+k*15.;
            vec2 st=vec2(s*260.+k*14.31,travel*136.-phase*period);
            st.x+=hash12(vec2(mod(floor(st.y),period),k+11.));
            vec2 cell=floor(st);
            cell.y=mod(cell.y,period);
            float a=hash12(cell);
            float alpha=bell((s+.008*(a-.5))/spread)*(.19+.75*a);
            float fringe=smoothstep(.91,.995,a);
            alpha+=fringe*bell(s/.023)*.74*(1.-smoothstep(.24,.55,length((fract(st)-.5)*vec2(1.,1.22))));
            alpha=sat(alpha);
            col=mix(col,vec3(.68,.346,.106)*max(.23,.48+.78*a-.31*s/spread),alpha);
        }
    }
    // Ballistic splashes off the impact point, depth tested against the bed.
    if(length(q.xz)<.21&&q.y>.74&&q.y<1.08){
        for(int i=0;i<96;i++){
            vec3 seed=hash33(vec3(float(i),23.,7.));
            float age=fract(phase*(6.+floor(seed.x*5.))+seed.z);
            float angle=seed.y*6.283185;
            vec2 pos=vec2(cos(angle),sin(angle))*(.008+age*(.056+.122*seed.x));
            vec3 center=vec3(pos.x,.88+age*(.1+.28*seed.z)-age*age*.56,pos.y);
            float d=dot(center-eye,ray);
            float miss=length(eye+d*ray-center);
            if(d<t)col=mix(col,vec3(.88,.47,.18)*(.22+seed.x),1.-smoothstep(.0004,.0021+.001*seed.y,miss));
        }
    }
    return col;
}
void main(){
    setup();
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec3 c=.5*(render(uv+vec2(.24,.15)/uResolution.y)+render(uv-vec2(.24,.15)/uResolution.y));
    c=pow(acesToneMap(max(c,vec3(.0))),vec3(1./2.2));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
