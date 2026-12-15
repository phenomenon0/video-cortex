#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-ice-lib-07-snowmelt-sun-cups
// Ablation hollows in granular spring snow on a rolling alpine slope.
// uResolution is the viewport size in pixels.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform int uLightMode; // 0 studio, 1 neutral, 2 grazing, 3 backlit
uniform int uCamMode;   // 1 macro
uniform float uTime;
uniform float uOpen;
out vec4 fragColor;

// A smooth shoulder preserves separation between the brightest ice facets.
vec4 resolveSnow(vec3 rgb) {
    vec3 high = max(rgb - .82, vec3(0));
    rgb = min(rgb, vec3(.82)) + .17 * (1.0 - exp(-high / .17));
    if (uLightMode == 1) rgb = vec3(dot(rgb, vec3(.2126,.7152,.0722)));
    return vec4(rgb, 1);
}

float hash(vec2 p) {
    vec3 q = fract(p.xyx * vec3(.1031,.11369,.13787));
    q += dot(q,q.yzx+19.19);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f*f*(3.0-2.0*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.0),f.x),f.y);
}
// One unit is the characteristic cup spacing. Neighbouring melt fronts
// meet at narrow divides, softened by erosion along the crest.
float bed(vec2 p){
    return .32*sin(.62*p.x+.37*p.y)+.27*(noise2(.49*p+7.)-.5);
}
float relief(vec2 p){
    vec2 q=p+vec2(-.21*p.y,0.);
    q+=.61*(vec2(noise2(.78*p),noise2(.78*p+12.))-.5);
    q+=.096*(vec2(noise2(p*3.2),noise2(p*3.2+3.))-.5);
    float a=2.;
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 id=floor(q)+vec2(i,j);
        vec2 d=q-id-.5-.81*(vec2(hash(id+1.3),hash(id+3.8))-.5);
        float b=dot(d,d)*(.85+.28*hash(id+2.))+.115*hash(id+5.);
        float f=max(0.,1.-abs(a-b)/.083);
        a=min(a,b)-.02075*f*f;
    }
    return (.64+.31*noise2(p*.56+31.))*(sqrt(.157+a)-.43)+.024*(noise2(7.*p)-.5)+.012*(noise2(17.*p)-.5)+.005*(noise2(37.*p)-.5);
}
float heightAt(vec2 p){return bed(p)+relief(p);}
vec3 intersectSnow(vec3 ro,vec3 rd){
    float t=(1.45-ro.z)/rd.z, prev=t;
    for(int i=0;i<512;i++){
        vec3 p=ro+rd*t;
        float gap=p.z-heightAt(p.xy);
        if(gap<.00025){
            if(gap<0.)for(int j=0;j<12;j++){
                float m=.5*(prev+t);
                vec3 s=ro+rd*m;
                if(s.z<heightAt(s.xy))t=m;else prev=m;
            }
            break;
        }
        prev=t;
        t+=gap/(1.15*length(rd.xy)-rd.z);
    }
    return ro+rd*t;
}
float shadow(vec3 p, vec3 l){
    float v=1.,s=.023;
    for(int i=0;i<52;i++){
        float gap=p.z+.003+l.z*s-heightAt(p.xy+l.xy*s);
        v=min(v,smoothstep(-.031,.046,gap/(.21+s))+smoothstep(2.,3.,s));
        if(v<.001||s>3.)break;
        s+=clamp(.7*gap,.018+.038*s,.29);
    }
    return v;
}
float crust(vec2 p){
    p+=.007*vec2(noise2(p*51.),noise2(p*46.+4.));
    vec2 q=mat2(.8,.6,-.6,.8)*p;
    return .0026*noise2(q*33.)+.0014*noise2(p*71.)+.0009*noise2(q*154.)+.0006*noise2(p*287.);
}
void main(){
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec3 ro=vec3(.32,-3.07,2.44);
    vec3 fw=normalize(vec3(0,1,-.83));
    if(uCamMode==1)uv=.4*uv+vec2(.166,-.046);
    vec3 rd=normalize(fw+1.01*(vec3(uv.x,0,0)+uv.y*vec3(0,-fw.z,fw.y)));
    vec3 p=intersectSnow(ro,rd);
    vec2 x=p.xy;
    float r=relief(x);
    float e=.006;
    vec2 d=vec2(e,0);
    vec3 n=normalize(vec3(heightAt(x-d)-heightAt(x+d),heightAt(x-d.yx)-heightAt(x+d.yx),2.*e));
    float px=length(ro-p)*(uCamMode==1?.4:1.)/uResolution.y;
    vec2 k=vec2(max(.0018,px*.65),0.);
    vec2 slope=vec2(crust(x-k)-crust(x+k),crust(x-k.yx)-crust(x+k.yx))/(2.*k.x);
    vec3 ns=normalize(n+vec3(slope,0));
    float phase=6.2831853*fract(uTime/3.);
    float a=(uLightMode==3?1.44:2.40)+.64*sin(phase);
    float elevation=(uLightMode==2?.18:uLightMode==3?.32:.49)+.115*cos(phase);
    vec3 l=normalize(vec3(cos(a),sin(a),elevation));
    float vis=shadow(p,l);
    // Enclosure and bounce at two length scales
    float rim=0.;
    for(int i=0;i<6;i++){
        float b=float(i)*1.04719755;
        vec2 dir=vec2(cos(b),sin(b));
        rim+=max(0.,max((heightAt(x+.18*dir)-p.z)/.18,(heightAt(x+.43*dir)-p.z)/.43));
    }
    float skyView=exp(-rim*.32);
    float openSky=smoothstep(.06,.31,r);
    float direct=max(0.,dot(ns,l))*vis;
    float wrap=smoothstep(-.36,.42,dot(n,l))*(.25+.75*vis);
    vec3 sky=mix(vec3(.16,.36,.53),vec3(.53,.67,.80),skyView)*(.87+.13*n.z);
    sky+=vec3(.088,.084,.07)*openSky;
    vec3 snow=sky+vec3(.61,.43,.24)*direct+vec3(.135,.107,.073)*wrap;
    vec2 grainUV=mat2(.92,.39,-.39,.92)*x+.002*vec2(noise2(x*84.),noise2(x*107.));
    float grain=noise2(261.*grainUV);
    float damp=(1.-smoothstep(.028,.115,r)) * smoothstep(.32,.76,noise2(1.3*x+4.));
    float silt=smoothstep(.71,.92,.57*grain+.26*noise2(x*65.)+.25*noise2(x*12.));
    snow*=1.-damp*(.083+.31*silt);
    vec3 halfV=normalize(l-rd);
    float sparkle=pow(max(0.,dot(ns,halfV)),75.)*vis;
    snow+=.115*(dot(ns-n,l))+.095*(grain-.5)+sparkle*(.05+1.95*smoothstep(.73,.95,grain));
    fragColor=resolveSnow(snow);
}
