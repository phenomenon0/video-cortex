#version 300 es
// Granular 15 | Vibrated standing grain heaps, slow motion
// Hash without Sine adapted from David Hoskins. ACES fit by Krzysztof Narkowicz.
// Rounded box distances after Inigo Quilez. See THIRD_PARTY_NOTICES.md.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-granular-lib-15-vibrated-standing-grain-heaps
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uCamMode,uLightMode;
out vec4 fragColor;
const float TAU=6.28318530718, pitch=.019, stride=.01645;
float phase,drive,wave;
float sq(float a){return a*a;}
float sat(float a){return clamp(a,0.,1.);}
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec3 hash33(vec3 p3) {
    p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yxx) * p3.zyx);
}

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// Plate coordinates, y=0 at the working face. Subharmonic triangular
// lattice with interstitial heaps responding on the opposite half cycle.
vec2 bed(vec2 p){
    float r=length(p);
    vec2 q=mat2(.956,.293,-.293,.956)*p+.027*sin(p.yx*7.+vec2(.2,2.4))+.009*sin(p*18.+p.yx*9.);
    vec2 a=fract(q/vec2(.84,1.45492)+.5)-.5;
    vec2 b=abs(a)-.5;
    float d=min(length(a*vec2(.84,1.45492)),length(b*vec2(.84,1.45492)));
    float e=min(length((abs(a)-vec2(0,.33333))*vec2(.84,1.45492)),length((abs(a)-vec2(.5,.16667))*vec2(.84,1.45492)));
    float h=.203-.686*d, l=.086-.54*e+.043*(vnoise2(p*4.+7.)-.5);
    float mode=h>l?1.:-1.;
    // Smooth saddles where the two families feed the same shallow apron.
    float base=max(h,l)+.023*sq(max(0.,1.-abs(h-l)/.092));
    if(uOpen>0.){
        float radius=length(q);
        float ring=floor(radius/.42+.5);
        float pulse=cos(6.*atan(q.y,q.x+1.e-7))*smoothstep(.1,.4,radius);
        base=mix(base,.119+.035*pulse-.64*abs(radius-.42*ring),sat(uOpen));
        mode=mix(mode,cos(3.14159265*ring),sat(uOpen));
    }
    base+=.029*(vnoise2(p*16.)-.5)+.019*(vnoise2(p*38.)-.5);
    base=max(base,.006-.66*(1.23-r));
    float crest=smoothstep(.0,.21,base);
    return vec2(base+mode*wave*.074*crest,base);
}
float box(vec2 p,vec2 b){
    vec2 d=abs(p)-b;
    return min(max(d.x,d.y),0.)+length(max(d,0.));
}
vec2 nearer(vec2 a,vec2 b){return a.x<b.x?a:b;}
vec2 hardware(vec3 p){
    float r=length(p.xz);
    vec2 h=vec2(box(vec2(r,p.y+.053),vec2(1.339,.042))-.011,1);
    vec2 rim=vec2(r-1.295,p.y-.061);
    float lip=box(rim,vec2(.046,.059))-.009;
    if(r>1.23){
        float u=mod(atan(p.z,p.x)+TAU/16.,TAU/8.)-TAU/16.;
        vec2 s=r*vec2(cos(u),sin(u))-vec2(1.295,0);
        float bore=length(s);
        lip=max(lip,min(.035-bore,p.y-.105));
        vec2 v=abs(s);
        float hex=max(v.x,dot(v,vec2(.5,.8660254)));
        float screw=box(vec2(bore,p.y-.119),vec2(.028,.011))-.003;
        screw=max(screw,min(.013-hex,p.y-.117));
        h=nearer(h,vec2(screw,2));
    }
    h=nearer(h,vec2(lip,3));
    h=nearer(h,vec2(box(vec2(r,p.y+.136),vec2(.814,.023))-.007,2));
    float y=p.y+drive;
    h=nearer(h,vec2(max(box(vec2(r,y+.246),vec2(.945,.064))-.015,min(.85-r,y+.232)),4));
    h=nearer(h,vec2(box(vec2(r,p.y+.201),vec2(.72,.081))-.004,4));
    return h;
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);
    return normalize(k.xyy*hardware(p+.00045*k.xyy).x+k.yyx*hardware(p+.00045*k.yyx).x+
        k.yxy*hardware(p+.00045*k.yxy).x+k.xxx*hardware(p+.00045*k.xxx).x);
}
// Exact ray/sphere roots in transverse rows. Every surface site persists
// during an entire cycle. Inner layers slide beneath it as the crest dilates.
struct Hit {float t;vec3 n;vec3 seed;float depth;float air;};
vec2 site(vec2 id,vec3 seed){
    vec2 a=vec2((id.x+.25+(.5*mod(id.y,2.)+.78*(hash12(vec2(id.y,23.))-.5)))*pitch,id.y*stride);
    return a+.0085*(seed.xy-.5)+.011*sin(a.yx*vec2(24.,19.)+2.*sin(a*10.))+.003*sin(a.yx*61.);
}
Hit grains(vec3 o,vec3 ray,float stop){
    Hit best=Hit(stop,vec3(0),vec3(0),0.,0.);
    float start=(.53-o.y)/ray.y;
    float z0=min(1.26,o.z+start*ray.z);
    float row=ceil(z0/stride)+1.;
    float col=floor(o.x/pitch);
    if(abs(o.x)>1.24)return best;
    for(int i=0;i<110;i++,row-=1.){
        float z=row*stride;
        float t=(z-o.z)/ray.z;
        if(z< -1.26||t>best.t+.055)break;
        float y=o.y+ray.y*t;
        if(y<-.055||y>.53)continue;
        for(int j=-2;j<=2;j++){
            vec2 id=vec2(col+float(j),row);
            vec3 seed=hash33(vec3(id,4.3));
            vec2 xz=site(id,seed);
            float radius=.0082+.00161*seed.z;
            if(abs(xz.x-o.x)>radius+.005||length(xz)>1.224)continue;
            vec2 h=bed(xz);
            float chance=hash12(id+17.5);
            if(h.y<-.022&&chance>.027)continue;
            if(chance>.036+.964*smoothstep(-.020,.018,h.y))continue;
            float u=fract(phase*4.+.13*seed.x+.08*sin(9.*xz.x+5.*xz.y)+.59);
            float jump=max(0.,1.-sq((u-.36)/.36));
            float lift=jump*(.003+.008*chance+smoothstep(.936,1.,chance)*(.024+.104*smoothstep(.04,.19,h.y)));
            float top=max(radius,h.x+.006+(seed.x-.5)*.013);
            if(y>top+lift+.05)continue;
            for(int k=0;k<6;k++){
                float layer=float(k);
                vec3 rnd=k==0?seed:hash33(vec3(id,layer+15.));
                float rad=k==0?radius:.0099;
                vec2 pos=xz;
                if(k>0)pos+=(rnd.xy-.5)*.009;
                float cy=top-layer*.0145;
                if(k>0){
                    if(cy<=-.004)break;
                    rad*=smoothstep(-.004,.009,cy);
                }
                cy=max(rad,cy)+(k==0?lift:0.);
                vec3 delta=vec3(pos.x,cy,pos.y)-o;
                float proj=dot(delta,ray);
                vec3 b=ray*proj-delta;
                float disc=rad*rad-dot(b,b);
                if(disc>0.){
                    float root=sqrt(disc);
                    if(proj-root<best.t)best=Hit(proj-root,(b-root*ray)/rad,rnd,layer,k==0?lift:0.);
                }
            }
        }
    }
    return best;
}
// Local footprint and cast shadows of individual beads on exposed plate.
float contacts(vec2 p,vec3 L){
    float oc=1.;
    vec2 id0=floor(p/vec2(pitch,stride));
    for(int y=-3;y<=3;y++)for(int x=-3;x<=3;x++){
        vec2 id=id0+vec2(x,y);
        vec3 seed=hash33(vec3(id,4.3));
        vec2 q=site(id,seed);
        if(length(q)>1.224||length(q-p)>.049)continue;
        float chance=hash12(id+17.5);
        vec2 h=bed(q);
        if(h.y<-.022&&chance>.027)continue;
        if(chance>.036+.964*smoothstep(-.020,.018,h.y))continue;
        float u=fract(phase*4.+.13*seed.x+.08*sin(9.*q.x+5.*q.y)+.59);
        float jump=max(0.,1.-sq((u-.36)/.36));
        float lift=jump*(.003+.008*chance+smoothstep(.936,1.,chance)*(.024+.104*smoothstep(.04,.19,h.y)));
        float rad=.0082+.00161*seed.z;
        vec3 d=vec3(q.x-p.x,rad+lift,q.y-p.y);
        float a=smoothstep(.007,.024,length(d));
        float b=smoothstep(.003,.016,length(d-L*max(0.,dot(L,d))));
        oc=min(oc,mix(.08+.92*a*b,1.,smoothstep(.021,.036,length(q-p))));
    }
    return oc;
}
float shade(vec3 p,vec3 l){
    float vis=1.;
    for(int i=1;i<=15;i++){
        float t=.019*float(i)+.002*sq(float(i));
        vec3 q=p+t*l;
        if(q.y>.33)break;
        float height=length(q.xz)>1.24?.129:max(0.,bed(q.xz).x+.013);
        vis=min(vis,smoothstep(-.23,.22,(q.y-height)/t));
    }
    return vis;
}
vec3 render(vec2 uv){
    bool close=uCamMode==1;
    vec3 view=normalize(vec3(0,close?.54:.89,1));
    vec3 ray=-view;
    vec3 o=vec3(0,(close?.128:-.052)-drive,0)+view*4.+(close?.93:2.23)*(vec3(uv.x,view.z*uv.y,-view.y*uv.y));
    float t=(.15-o.y)/ray.y;
    float end=(-.325-drive-o.y)/ray.y;
    float mat=0.;
    for(int k=0;k<95;k++){
        vec2 s=hardware(o+t*ray);
        if(s.x<.00022){mat=s.y;break;}
        t+=s.x*.9;
        if(t>end)break;
    }
    if(mat==0.)t=end;
    Hit grain=grains(o,ray,t);
    vec3 p=o+min(t,grain.t)*ray;
    vec3 L=normalize(uLightMode==2?vec3(1,.21,.13):uLightMode==3?vec3(.16,.44,-1):vec3(-1,.57,-.34));
    vec3 H=normalize(view+L);
    float r=length(p.xz);
    if(grain.t<t){
        vec3 n=grain.n;
        float sh=shade(p+n*.004,L);
        float d=sat(dot(n,L));
        float ao=(.24+.76*sat(n.y*.65+.46+.6*sat(grain.air*50.)))*exp(-.53*grain.depth);
        float pigment=hash12(grain.seed.xy*119.);
        vec3 gold=mix(vec3(.51,.162,.028),vec3(.88,.51,.154),pigment);
        vec3 c=gold*(.069+.065*sat(n.y)+sh*(1.02*d+.047));
        c+=vec3(1,.79,.48)*sh*(1.1+pigment)*pow(sat(dot(n,H)),38.+42.*grain.seed.z);
        c+=vec3(.27,.31,.36)*pow(sat(dot(n,normalize(vec3(.81,.49,-.32)))),12.);
        return c*ao;
    }
    if(mat==0.){
        float shadow=smoothstep(1.29,1.66,length(p.xz+.34*L.xz/L.y));
        float ao=smoothstep(.93,1.64,r);
        return vec3(.036,.049,.059)*(.19+.81*shadow)*(.23+.77*ao)*(.65+.44*vnoise2(p.xz*3.)+.09*hash12(floor(p.xz*460.)));
    }
    vec3 n=normalAt(p);
    vec3 R=reflect(ray,n);
    vec2 rad=p.xz/max(.0001,r);
    float lathe=vnoise2(vec2(r*510.,2.))-.5;
    float fan=exp(-sq(dot(rad,vec2(-H.z,H.x))*6.));
    float reflection=.062+.10*sat(R.y)+1.65*pow(sat(dot(R,normalize(vec3(-.79,.32,.51)))),12.)
        +2.2*exp(-sq((R.x-.62)*9.))+.64*exp(-sq((R.x+.26)*17.));
    reflection+=n.y*n.y*(.53*fan+.04+lathe*.095);
    float finish=vnoise2(vec2(atan(p.z,p.x)*32.,p.y*710.))-.5;
    reflection*=1.+.27*finish*(1.-abs(n.y))+.11*lathe*abs(n.y);
    vec3 metal=vec3(.26,.34,.42);
    if(mat==2.)metal=vec3(.91,.48,.14);
    if(mat==4.)metal=vec3(.075,.082,.09);
    if(mat==1.&&p.y>-.001&&r<1.24){
        float sh=shade(p,L);
        float proximity=smoothstep(-.065,.018,bed(p.xz).x);
        return (metal*(.12+.26*fan+.064*lathe)+vec3(.065,.022,.003)*proximity)*(.29+.71*sh)*(1.-.54*proximity)*contacts(p.xz,L);
    }
    if(mat==3.&&n.y>.99){
        float a=atan(p.z,p.x)*144./TAU;
        if(abs(fract(a+.5)-.5)<.056&&r<1.263+.013*(1.-step(1.,mod(a+.5,4.))))metal*=3.7;
    }
    if(mat==3.&&r>1.34)reflection*=.51+.36*smoothstep(.0,.14,p.y);
    if(mat==3.&&r<1.266&&p.y<.126)reflection*=.32;
    if(mat==2.&&p.y>.1&&p.y<.122)reflection*=.095;
    if(mat==1.&&p.y<-.002)reflection*=.19;
    return metal*reflection+.005;
}
vec3 resolve(vec2 xy){
    vec3 x=render((xy-.5*uResolution)/uResolution.y);
    return pow(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.),vec3(.454545));
}
void main(){
    phase=fract(uTime/3.);
    drive=.016*sin(TAU*4.*phase);
    wave=cos(TAU*(2.*phase+.19));
    vec2 p=gl_FragCoord.xy;
    vec3 c=.25*(resolve(p+vec2(.125,.375))+resolve(p-vec2(.125,.375))+
                resolve(p+vec2(-.375,.125))+resolve(p-vec2(-.375,.125)));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1);
}
