#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
// Napalm ground fire wall | x follows the spill, +z faces the wet apron.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-vfx-realistic-lib-04-napalm-ground-fire-wall
// Original study helpers: David Hoskins hash, Jorge Jimenez IGN,
// Krzysztof Narkowicz filmic fit. See THIRD_PARTY_NOTICES.md.
float phase,boost;
float sq(float x){return x*x;}
float sat(float x){return clamp(x,0.,1.);}
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}
float ign(vec2 fragCoord) {
    vec3 magic = vec3(0.06711056, 0.00583715, 52.9829189);
    return fract(magic.z * fract(dot(fragCoord, magic.xy)));
}
float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i + vec2(0.0, 0.0));
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}
const mat2 M2 = mat2(0.80, -0.60, 0.60, 0.80);

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 4; i++) {
        v += a * noise2(p);
        p = M2 * p * 2.04 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}
float asphaltCracks(vec2 p) {
    vec2 n = floor(p);
    vec2 f = fract(p);
    float md1 = 8.0;
    float md2 = 8.0;
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 g = vec2(float(i), float(j));
            vec2 o = vec2(hash12(n + g), hash12(n + g + vec2(43.7, 19.3)));
            vec2 r = g + o - f;
            float d = dot(r, r);
            if (d < md1) {
                md2 = md1;
                md1 = d;
            } else if (d < md2) {
                md2 = d;
            }
        }
    }
    return sqrt(md2) - sqrt(md1);
}
vec3 acesFilm(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}
// Periodic vertical lattice. Wrap corners independently, so both the field
// and its first derivative survive the join as parcels flow upward.
vec4 random4(vec4 p){
    p=fract(p*.1031);
    p*=p+33.33;
    return fract(p*(p+p));
}
float flow(vec3 p,float period){
    p.y-=phase*period;
    vec3 i=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    vec4 k=i.x+i.z*113.+vec4(0,1,113,114);
    vec2 y=mod(i.y+vec2(0,1),period)*37.;
    vec4 a=mix(random4(k+y.x),random4(k+y.y),f.y);
    return mix(mix(a.x,a.y,f.x),mix(a.z,a.w,f.x),f.z)-.5;
}
float bed(float x){
    return .19*(noise2(vec2(x*1.8,4.2))-.5)+.075*(noise2(vec2(x*6.,12.))-.5);
}
float heart(float x){return exp(-sq((x+.14)*1.22));}
float source(float x){
    return boost*(.12+1.42*heart(x)+.47*noise2(vec2(x*3.,2.7))+.16*noise2(vec2(x*11.,8.)));
}
float span(float x){return 1.-smoothstep(2.38,3.18,abs(x+.3));}
// Rising column broadens and leans downwind. Low frequencies define the
// optical paths towards skylight and the luminous underside.
float cloud(vec3 p){
    float y=p.y;
    p.x-=.33*y;
    p.z+=.17*y;
    vec3 q=p*vec3(1.9,1.65,2.1);
    float n=flow(q,6.);
    q.xz+=vec2(flow(q+6.8,6.),n)*.98;
    float b=flow(q*2.16,13.);
    return .37+.31*y-length(p.xz*vec2(.73,1.))+.93*n+.59*b;
}
vec3 sky(vec3 d){
    return vec3(.028,.039,.057)*(uLightMode==3?2.1:1.)*exp(-max(d.y,0.)*2.7);
}
vec4 volume(vec3 ro,vec3 rd,float limit,bool reflected){
    float t=max(0.,(ro.z-1.55)/(-rd.z));
    float farT=min(limit,(ro.z+2.5)/(-rd.z));
    vec3 col=vec3(0);
    float T=1.;
    float offset=.5;
    vec3 light=normalize(uLightMode==2?vec3(1,.1,.2):uLightMode==3?vec3(.24,.4,-1):vec3(-.8,.65,.42));
    for(int i=0;i<410;i++){
        if(t>=farT||T<.02)break;
        vec3 p=ro+rd*t;
        float stepL=mix(.006,.047,smoothstep(.32,.87,abs(p.z)))*(reflected?2.1:1.);
        stepL=min(stepL,farT-t);
        p+=rd*(stepL*(offset+.21*(ign(gl_FragCoord.xy+float(i)*.57)-.5)));
        t+=stepL;
        float h=max(0.,p.y);
        float smoke=0.,burn=0.,temp=0.;
        if(h>.25){
            float c=cloud(p);
            vec3 v=p*5.4;
            v.x+=flow(v,19.)*1.6;
            c+=.38*flow(v*1.81,35.)+.19*flow(v*3.8,74.)+.096*flow(v*8.,154.);
            smoke=smoothstep(-.10,.22,c)*smoothstep(.65,1.91,h)*9.*(1.-smoothstep(1.24,1.55,p.z))*smoothstep(-2.5,-2.02,p.z);
        }
        if(abs(p.z)<.84 && h<2.6){
            float lift=smoothstep(0.,.68,h);
            vec3 q=p*vec3(3.5,2.16,1.1);
            q.x-=.55*h;
            vec3 w=vec3(flow(q,8.),flow(q+14.2,8.),flow(q+5.7,8.));
            vec3 r=q+w*1.48;
            // Fine eddies fold the flame sheet at successively shorter scales.
            vec3 sheet=vec3(p.x+.55*p.z,h+.12*p.z,p.z*.09)*vec3(9.,6.,2.);
            sheet.xy+=1.8*w.xy;
            vec2 small=vec2(flow(sheet,22.),flow(sheet+8.2,22.));
            sheet.xy+=small*1.45;
            float lace=flow(sheet*2.43,53.);
            float edge=lace+.55*flow(sheet*5.13+lace*1.5,112.);
            r.xy+=.42*small;
            float a=flow(r*2.13,17.);
            float b=flow(r*4.34+1.4*a,35.);
            float f=flow(r*9.1+b*1.8,73.);
            float curl=flow(r*15.+f,120.);
            float x=p.x-lift*(.2*h+.53*w.x+.17*a);
            float z=p.z-bed(x)+lift*(.1+.48*w.z+.2*b)+.06*a;
            float H=source(x);
            float mixGas=1.-h/H-abs(z)/(.055+.092*H)+(.38+.89*lift)*(w.y+.77*a+.49*b+.28*f+.12*curl)+(.22+.52*lift)*(edge+.6*small.y);
            burn=smoothstep(-.14,.17,mixGas)*span(x)*(1.-smoothstep(2.,2.58,h));
            temp=sat(.32+.52*mixGas+.73*a+.49*b+.24*f+.12*curl+.44*edge-.065*h);
            burn*=.32+.68*smoothstep(.08,.76,temp);
            smoke+=span(x)*smoothstep(.08,.56,h)*smoothstep(-.6,.06,mixGas)*3.4;
            smoke*=1.-.96*burn;
        }
        float extinction=smoke+burn*5.;
        if(extinction<.001)continue;
        vec3 radiance=vec3(0);
        if(smoke>.001){
            float shadow=exp(-2.*sat(cloud(p+.21*light)+.32)-2.6*sat(cloud(p+.6*light)+.26));
            float bounce=exp(-2.4*max(0.,h-.69)-abs(p.z)*1.5-1.9*sat(cloud(p-vec3(0,.23,0))+.17));
            radiance=smoke*(vec3(.004,.005,.007)+vec3(.063,.078,.098)*shadow*(uLightMode==3?2.4:1.)+vec3(.67,.091,.009)*bounce);
        }
        vec3 flame=vec3(4.1,.061+1.51*sq(temp),.003+.50*sq(sq(temp)))*(.13+1.48*temp);
        radiance+=flame*burn*5.*(uLightMode==1?.13:1.);
        float through=exp(-extinction*stepL);
        col+=T*(1.-through)*radiance/extinction;
        T*=through;
    }
    return vec4(col,T);
}
// Distant hangar roofline and defocused apron lights through haze.
vec3 distanceHaze(vec3 rd){
    vec2 q=vec2(atan(rd.x,-rd.z),rd.y);
    float roof=.049*noise2(vec2(q.x*7.,3.))+.021*hash12(vec2(floor(q.x*14.),3.));
    vec3 c=sky(rd)*(.47+.53*smoothstep(roof-.025,roof+.021,q.y));
    for(int j=-1;j<=1;j++){
        float id=floor(q.x*26.)+float(j);
        float a=hash12(vec2(id,6.));
        vec2 delta=q-vec2((id+.09+.81*hash12(vec2(id,19.)))/26.,.003+.026*hash12(vec2(id,12.)));
        float d=dot(delta,delta);
        c+=mix(vec3(.24,.096,.03),vec3(.16,.22,.26),step(.79,a))*smoothstep(.54,.88,a)*
            (.62*exp(-d*87000.)+.092*exp(-d*3000.));
    }
    return c;
}
vec3 pavement(vec2 p,vec3 rd,float t){
    float grit=noise2(p*156.);
    float relief=fbm2(p*27.);
    float crack=1.-smoothstep(.001,.02,asphaltCracks(p*1.34+.22*fbm2(p*13.)));
    float pool=fbm2(p*1.6)+.25*relief+.1*grit-.13*abs(p.y-.8);
    float wet=smoothstep(.57,.64,pool);
    vec2 slope=vec2(grit-.5,relief-.46)*mix(.42,.017,wet);
    vec3 R=reflect(rd,normalize(vec3(slope.x,1,slope.y)));
    R.y=max(.002,R.y);
    R.z=min(-.12,R.z);
    R=normalize(R);
    vec4 reflected=volume(vec3(p.x,0,p.y),R,9.,true);
    float fresnel=.045+.89*pow(max(0.,1.+rd.y),5.);
    float fire=(.94+.24*flow(vec3(p.x*3.,1.,1.),8.))*span(p.x)*source(p.x)/(.24+sq(p.y-bed(p.x)));
    vec3 base=(.4+relief+grit*.4)*(vec3(.009,.014,.022)*(uLightMode==2?1.7:1.)+vec3(.053,.013,.002)*fire);
    vec3 col=base*(1.-wet*.79)+(reflected.rgb+reflected.a*sky(R))*fresnel*mix(.15,1.,wet);
    return mix(col*(1.-.73*crack*(1.-wet)),distanceHaze(rd),smoothstep(7.,26.,t));
}
void main(){
    phase=fract(uTime/3.);
    boost=1.+.14*sat(uOpen);
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec3 ro=vec3(-2.63,1.13,4.35),target=vec3(0,.78,0);
    if(uCamMode==1){ro=vec3(-.9,.65,3.2);target=vec3(-.05,.86,0);}
    vec3 fw=normalize(target-ro),rt=normalize(cross(fw,vec3(0,1,0)));
    vec3 rd=normalize(fw*(uCamMode==1?2.08:1.31)+rt*uv.x+cross(rt,fw)*uv.y);
    float t=ro.y/max(-rd.y,.001);
    vec3 bg=t<26.?pavement((ro+t*rd).xz,rd,t):distanceHaze(rd);
    vec4 v=volume(ro,rd,t,false);
    vec3 col=v.rgb+v.a*bg;
    // Floating cinders with staggered lifetimes, projected in camera space.
    for(int i=0;i<74;i++){
        float k=float(i);
        float age=fract(phase+hash12(vec2(k,3.)));
        float x=hash12(vec2(k,7.))*4.3-2.2;
        float seed=hash12(vec2(k,17.));
        float y=age*(1.5+seed*1.66);
        vec3 c=vec3(x+.24*y+.086*sin(7.*y+k),y,.19+.24*seed);
        vec3 r=c-ro;
        vec2 d=uv-(uCamMode==1?2.08:1.31)*vec2(dot(r,rt),dot(r,cross(rt,fw)))/dot(r,fw);
        d.x-=d.y*(.2+.47*cos(7.*y+k));
        d.y*=.27;
        float fade=smoothstep(.04,.27,age)*(1.-smoothstep(.39,1.,age));
        col+=vec3(1.4,.28,.024)*fade*(.3+seed)*exp(-dot(d,d)*1150000.)*(.29+.71*v.a);
    }
    col+=vec3(.042,.007,.0007)*exp(-dot(uv+vec2(0,.15),uv+vec2(0,.15))*9.);
    col=pow(acesFilm(col),vec3(.45455))*.978;
    if(uLightMode==1)col=vec3(dot(col,vec3(.299,.587,.114)));
    fragColor=vec4(col,1);
}
