#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// Propagating flame wave corridor | votive processional way
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-vfx-animated-lib-03-propagating-flame-wave-corridor
// David Hoskins hashes, Inigo Quilez box SDF, Krzysztof Narkowicz ACES fit.
// See THIRD_PARTY_NOTICES.md.
const float TAU=6.28318530718,DZ=2.65,PILLAR_X=2.48,WAVE_K=TAU/(4.*DZ);
float phase;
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

float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 rot = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * noise2(p);
        p = rot * p * 2.04 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

float sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

struct FloorInfo {
    float grout;
    float wetness;
    float slabTone;
    vec3 normal;
};

FloorInfo evalFloor(vec2 xz, float phase) {
    FloorInfo fi;
    // Staggered weathered stone flagstone courses
    float row = floor(xz.y / 0.94);
    float rowOff = hash11(row * 17.31) * 0.88;
    vec2 st = vec2(xz.x + rowOff, xz.y);
    vec2 cellSize = vec2(0.86 + 0.22 * hash11(row * 5.7), 0.94);
    vec2 cid = floor(st / cellSize);
    vec2 f = fract(st / cellSize);

    float edgeWarp = (noise2(xz * 4.8) - 0.5) * 0.022;
    vec2 dEdge = min(f, 1.0 - f) * cellSize + edgeWarp;
    float minEdge = min(dEdge.x, dEdge.y);

    // Deep recessed dark mortar joints
    fi.grout = 1.0 - smoothstep(0.010, 0.038, minEdge);
    fi.slabTone = 0.64 + 0.46 * hash12(cid + vec2(row * 3.1, 1.7));

    // Organic broken puddles across the flagstones (mirror-glossy pools vs rough dark slate)
    float pMacro = fbm2(xz * vec2(0.62, 0.44) + vec2(2.3, 1.1));
    float pDetail = fbm2(xz * vec2(2.1, 1.7) + vec2(7.1, 3.8));
    float puddleField = pMacro * 0.78 + pDetail * 0.22;
    float centerBias = 0.09 * (1.0 - smoothstep(0.25, 2.05, abs(xz.x)));
    fi.wetness = smoothstep(0.43, 0.57, puddleField + centerBias) * (1.0 - 0.85 * fi.grout);

    // Rich weathered stone surface relief + per-slab tilt
    vec2 randTilt = (hash22(cid) - 0.5) * 0.055;
    float h0 = fbm2(xz * 6.0);
    float hx = fbm2(xz * 6.0 + vec2(0.035, 0.0));
    float hz = fbm2(xz * 6.0 + vec2(0.0, 0.035));
    vec3 stoneN = normalize(vec3((h0 - hx) * 1.75 + randTilt.x, 1.0, (h0 - hz) * 1.75 + randTilt.y));

    // Stone slab bevel near mortar joints
    vec2 edgeDir = vec2(
        (1.-smoothstep(0.01, 0.07, f.x * cellSize.x)) - (1.-smoothstep(0.01, 0.07, (1.0 - f.x) * cellSize.x)),
        (1.-smoothstep(0.01, 0.07, f.y * cellSize.y)) - (1.-smoothstep(0.01, 0.07, (1.0 - f.y) * cellSize.y))
    );
    stoneN = normalize(stoneN + vec3(edgeDir.x, 0.0, edgeDir.y) * 0.24);

    // Subtle animated ripples on wet puddles synced to the propagating flame wave
    float waveRip = sin(xz.y * WAVE_K * 3.0 - TAU * phase * 2.0 + xz.x * 2.6) * 0.012
                  + sin(xz.x * 7.2 + xz.y * 4.5 - TAU * phase) * 0.008;
    vec3 puddleNorm = normalize(vec3(waveRip * 0.9, 1.0, waveRip * 1.2));

    fi.normal = normalize(mix(stoneN, puddleNorm, fi.wetness * 0.92));
    return fi;
}

// ----------------------------------------------------------------------------
vec3 acesTonemap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// ----------------------------------------------------------------------------

float surge(float i){
    float v=.5+.5*cos(TAU*(phase-.36-.25*(i-1.)));
    return v*v*v;
}
float course(float r,float y,float w,float h,float b){
    vec2 d=vec2(r-w,abs(y)-h)+b;
    return length(max(d,0.))+min(max(d.x,d.y),0.)-b;
}
vec2 scene(vec3 p){
    float x=abs(p.x),y=p.y;
    float i=clamp(floor(p.z/DZ+.5),1.,9.);
    vec2 q=vec2(x-PILLAR_X,p.z-i*DZ);
    float r=length(q);
    float d=max(1.76-x,y-.14);
    // Recessed bays in the outer walls
    float wall=max(5.8-x, y-3.4);
    float pier=max(max(4.86-x+.08*y,abs(q.y)-.47),y-4.85);
    float cap=max(max(4.94-x,abs(q.y)-.51),abs(y-4.68)-.13);
    float molding=max(5.53-x,abs(y-3.31)-.14);
    float foot=max(4.59-x,abs(y-.35)-.35);
    d=min(d,min(min(wall,pier),min(cap,min(foot,molding))));
    float gate=max(max(1.36-x+.035*y,abs(p.z-26.)-1.1),y-7.);
    gate=min(gate,max(max(1.06-x,abs(p.z-25.)-.22),y-6.5));
    gate=min(gate,max(abs(y-6.96)-.21,abs(p.z-26.)-1.45));
    d=min(d,min(gate,max(abs(p.z-26.)-1.25,abs(y-5.72)-1.14)));
    float id=2.;
    if(r-.94<d){
        float a=atan(q.y,q.x+.00001);
        float box=max(abs(q.x),abs(q.y));
        float pl=course(box,y-.245,.659,.105,.028);
        pl=min(pl,course(box,y-.47,.546,.14,.034));
        pl=min(pl,course(box,y-.635,.595,.061,.015));
        float helix=7.*a-7.8*y;
        float shaft=max((r-.344-.054*sin(helix)-.014*cos(2.*helix))*.54,abs(y-1.31)-.56);
        float stone=min(pl,shaft);
        float metal=min(course(r,y-.75,.437,.068,.017),course(r,y-1.867,.435,.091,.019));
        metal=min(metal,course(r,y-1.39,.42,.032,.008));
        metal=min(metal,max((r-.35-1.13*(y-1.94))*.65,abs(y-2.09)-.15));
        metal=min(metal,course(r,y-2.24,.729,.051,.014));
        metal=min(metal,course(r,y-2.186,.702,.016,.008));
        metal=min(metal,course(r,y-2.294,.739,.014,.006));
        metal=min(metal,course(r,y-1.753,.426,.021,.009));
        metal=min(metal,course(r,y-.855,.426,.017,.007));
        if(min(metal,stone)<d){d=min(metal,stone); id=metal<stone?3.:2.;}
    }
    return vec2(d,id);
}
float dist(vec3 p){return min(p.y,scene(p).x);}
vec3 normalAt(vec3 p){
    const vec2 k=vec2(1.,-1.);
    return normalize(k.xyy*dist(p+k.xyy*.001)+k.yyx*dist(p+k.yyx*.001)
                    +k.yxy*dist(p+k.yxy*.001)+k.xxx*dist(p+k.xxx*.001));
}
// Vertical lattice wraps at each octave so the flow never reverses.
float advect(vec2 p,float period){
    vec2 f=fract(p),i=floor(p);
    f=f*f*(3.-2.*f);
    vec2 a=vec2(i.x,mod(i.y,period)),b=vec2(i.x,mod(i.y+1.,period));
    return mix(mix(hash12(a),hash12(a+vec2(1,0)),f.x),
               mix(hash12(b),hash12(b+vec2(1,0)),f.x),f.y)-.5;
}
vec3 flames(vec3 o,vec3 d,float limit,vec3 bg,bool mirror){
    float trans=1.;
    vec3 sum=vec3(0);
    float side=sign(d.x);
    for(int j=1;j<=9;j++){
        float i=float(j);
        vec3 source=vec3(side*PILLAR_X,2.288,i*DZ);
        vec3 rel=source-o;
        float t=dot(rel.xz,d.xz)/dot(d.xz,d.xz);
        if(t-1.7>limit || trans<.02)break;
        vec3 m=o+d*t-source;
        float wave=surge(i);
        float seed=13.7*i+side*5.81;
        float height=.67+1.43*wave;
        float glow=length(m*vec3(1.,.67,1.)-vec3(0,height*.21,0));
        if(uLightMode!=1)sum+=trans*vec3(.32,.045,.004)*(.18+wave)*exp(-2.2*glow)*smoothstep(-1.,0.,limit-t);
        if(length(m.xz)>1.85||m.y< -1.4||m.y>height+2.65)continue;
        // Sparks launch from each bowl, cool and disappear before their age wraps.
        if(!mirror && uLightMode!=1){
            for(int a=0;a<17;a++){
                float key=float(a)+seed;
                vec2 rand=hash22(vec2(key,seed));
                float life=fract(phase*(1.+step(.48,rand.x))+hash11(key));
                vec3 spark=source+vec3(.65*(rand.x-.5)+life*(.58*sin(key)+.16*sin(key+life*6.)),life*(1.32+1.65*rand.y),rand.y-.5);
                vec3 diff=spark-o;
                float depth=dot(diff,d);
                vec3 sep=diff-d*depth;
                sep.y*=.34;
                float size=.002+depth*.00059;
                if(depth<limit)sum+=vec3(2.,.51,.056)*sin(life*3.14159)*(.22+wave)*exp(-dot(sep,sep)/(size*size))*trans;
            }
        }
        float dt=mirror?.066:(uCamMode==1?.012:.026);
        float start=max(.0,t-1.38);
        for(int k=0;k<232;k++){
            float s=start+(float(k)+.5)*dt;
            if(s>min(limit,t+1.38)||trans<.02)break;
            vec3 p=o+s*d-source;
            float h=p.y;
            if(h<0.||h>height*1.65||length(p.xz)>1.17)continue;
            float v=h/height;
            float across=dot(p.xz,normalize(vec2(d.z,-d.x)));
            float along=dot(p.xz,normalize(d.xz));
            vec2 st=vec2(across*4.1+along*.33+seed,h*2.18-phase*10.);
            float roll=advect(st*.5,5.);
            st.x+=roll*(1.34+v)+.28*sin(st.x+TAU*phase+2.*h);
            float eddy=advect(st,10.);
            st+=vec2(eddy,-roll)*1.75;
            float detail=advect(st*2.,20.)+.53*advect(st*4.,40.)+.24*advect(st*8.,80.);
            p.x+=h*(.11*side+.11*sin(3.*h-TAU*phase*2.+seed))+(roll*.45+eddy*.31)*smoothstep(0.,.55,v);
            float radius=length(p.xz);
            float fuel=.47-.479*v-radius+(.35+min(v,.39))*(eddy*.50+detail*.34+roll*.26);
            fuel+=.039*advect(st*16.,160.);
            fuel=mix(.48-radius,fuel,smoothstep(0.,.16,h));
            float density=smoothstep(-.018,.044,fuel)*(1.-smoothstep(.83,1.16,v));
            float heat=clamp(.19+fuel*1.92+.6*detail+.23*eddy-.19*v,0.,1.);
            vec3 emission=vec3(1.6+heat*2., .048+2.24*heat*heat,.005+.82*heat*heat*heat);
            if(uLightMode==1)emission=vec3(.13+.17*heat);
            float soot=smoothstep(.38,.88,v)*(1.-smoothstep(1.,1.62,v))
                      *smoothstep(-.21,.32,eddy+.53*detail)*exp(-3.6*radius*radius);
            float extinction=density*5.9+soot*1.55;
            vec3 smoke=vec3(.017,.013,.017)+vec3(.21,.041,.006)*(1.-smoothstep(.52,1.18,v));
            emission=mix(smoke,emission,density*5.9/max(extinction,.00001));
            float opacity=1.-exp(-dt*extinction);
            sum+=trans*opacity*emission*exp(-s*.046);
            trans*=1.-opacity;
        }
    }
    return sum+bg*trans;
}
vec3 shade(vec3 p,vec3 n,vec3 eye,float id){
    float ao=1.;
    for(int k=1;k<=4;k++){
        float l=.034*float(k*k);
        ao*=.6+.4*clamp(dist(p+n*l)/l,0.,1.);
    }
    vec2 st=vec2(p.x+.57*p.z,p.y+.036*p.z);
    float x=abs(p.x);
    vec2 local=vec2(x-PILLAR_X,p.z-DZ*round(p.z/DZ));
    float angle=atan(local.y,local.x+.000001);
    if(length(local)<.94 && p.y>.68)st=vec2(angle*.54,p.y);
    else if(n.y>.6)st=p.xz;
    else if(x>4.)st=vec2(p.z+.5*x,p.y);
    float grain=fbm2(st*11.);
    float wet=0.;
    float metal=step(2.5,id);
    vec3 base=mix(vec3(.093,.091,.087),vec3(.31,.15,.052),metal)*(.34+grain*1.4);
    if(id==1.){
        FloorInfo f=evalFloor(p.xz,phase);
        n=f.normal;
        wet=f.wetness;
        base*=f.slabTone*(1.-.81*f.grout)*(1.-.64*wet);
    }else{
        float patina=fbm2(st*4.6+grain);
        vec2 cuts=st*vec2(.83,1.85);
        cuts.x+=.5*mod(floor(cuts.y),2.);
        vec2 edges=abs(fract(cuts)-.5);
        if(x>4. || p.z>24.)base*=.26+.45*smoothstep(.0,.05,.5-max(edges.x,edges.y)+.064*(grain-.5));
        vec2 grit=vec2(noise2(st*173.),noise2(st*144.+22.))-.5;
        n=normalize(n+vec3(grit.x,grit.y,grain-.5)*.24);
        if(metal>.5){
            float teeth=abs(fract(angle*16./TAU)-.5);
            float line=abs(p.y-2.24)-.024+teeth*.079;
            float etch=min(abs(line),abs(abs(p.y-1.864)-.056));
            base*=.34+smoothstep(.003,.008,etch)*(.33+patina);
            base=mix(base,vec3(.036,.083,.072),smoothstep(.51,.75,patina));
        }
    }
    vec3 light=normalize(vec3(-.5,.78,.53));
    if(uLightMode==2)light=normalize(vec3(.93,.22,-.31));
    vec3 c=base*(vec3(.066,.111,.179)+vec3(.23,.44,.78)*max(dot(n,light),0.)*(uLightMode==2?3.:1.));
    float center=round(p.z/DZ);
    for(int k=-2;k<=2;k++){
        float i=center+float(k);
        if(i<1.||i>9.)continue;
        float w=surge(i);
        for(int b=0;b<2;b++){
            vec3 l=vec3((b==0?-1.:1.)*PILLAR_X,2.55+w*.46,i*DZ)-p;
            float power=(.98+4.8*w)/(dot(l,l)+.46)*(1.-smoothstep(4.6,6.6,abs(l.z)));
            if(k==0 && id>1. && p.y<2.16){
                vec2 atBowl=p.xz+l.xz*((2.18-p.y)/l.y);
                power*=mix(.14,1.,smoothstep(.43,.89,length(atBowl-(p.xz+l.xz))));
            }
            l=normalize(l);
            float spec=pow(max(0.,dot(n,normalize(l+eye))),mix(62.,119.,metal));
            c+=vec3(1.,.314,.066)*power*(base*max(0.,dot(n,l))+spec*mix(vec3(.118),base*4.,metal));
        }
    }
    if(id==1. && wet>.01){
        vec3 ray=reflect(-eye,n);
        if(ray.y>0.)c+=flames(p,ray,29.,vec3(.026,.046,.085),true)*wet*(.11+.71*pow(max(0.,1.-dot(n,eye)),4.));
    }
    if(uLightMode==1)c=base*2.*(.42+max(dot(n,normalize(vec3(.48,.8,-.6))),0.));
    return c*ao;
}
void main(){
    phase=fract(uTime/3.);
    vec2 uv=(gl_FragCoord.xy*2.-uResolution)/uResolution.y;
    bool macro=uCamMode==1;
    vec3 ro=macro?vec3(.4,1.79,.12):vec3(0,1.16,-3.4);
    vec3 fw=normalize(macro?vec3(1.94,1.21,2.53):vec3(0,.159,1));
    vec3 right=normalize(cross(vec3(0,1,0),fw));
    vec3 rd=normalize(fw*(macro?2.14:1.99)+uv.x*right+uv.y*cross(fw,right));
    float limit=rd.y<0.?min(38.,-ro.y/rd.y):38.;
    float id=limit<38.?1.:0.,t=0.;
    for(int k=0;k<135;k++){
        if(t>=limit)break;
        vec2 h=scene(ro+t*rd);
        if(h.x<.00065+t*.00014){limit=t;id=h.y;break;}
        t+=h.x*.91;
    }
    float sky=fbm2(rd.xy*vec2(4.,8.)+4.);
    vec3 bg=vec3(.009,.028,.057)*(.14+sky*sky*1.7)+vec3(.019,.018,.018)*fbm2(rd.xy*24.+sky*5.);
    float back=uLightMode==3?2.8:1.;
    vec3 mist=vec3(.015,.03,.054)+vec3(.68,.19,.024)*back*exp(-14.*length(rd.xy));
    if(id>0.){
        vec3 p=ro+rd*limit;
        bg=shade(p,id==1.?vec3(0,1,0):normalAt(p),-rd,id);
        bg=mix(bg,mist,1.-exp(-.00156*limit*limit));
    }else bg+=back*vec3(1.,.52,.15)*exp(-15.*length(rd.xy));
    vec3 col=flames(ro,rd,limit,bg,false);
    col=pow(.0019+.975*acesTonemap(col*(1.-.085*dot(uv,uv))),vec3(.454545));
    if(uLightMode==1)col=vec3(dot(col,vec3(.213,.715,.072)));
    fragColor=vec4(col,1.);
}
