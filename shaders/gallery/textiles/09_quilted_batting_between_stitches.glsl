#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-textiles-lib-09-quilted-batting-between-stitches
// Wholecloth quilt | a cut edge exposes the cotton batting under the stitched channels.
// WebGL2: draw a fullscreen triangle with uResolution set to the framebuffer size.
precision highp float;
precision highp int;
uniform float uTime,uOpen;
uniform int uCamMode,uLightMode;
uniform vec2 uResolution;
out vec4 fragColor;
const float PI=3.14159265359;
const float TAU=6.28318530718;
float sat(float x) { return clamp(x,0.,1.); }
float sq(float x) { return x*x; }
float hash(vec2 p) {
    vec3 v=fract(p.xyx*vec3(.1031,.11369,.13787));
    v+=dot(v,v.yzx+19.19);
    return fract((v.x+v.y)*v.z);
}
float noise(vec2 p) {
    vec2 i=floor(p), f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float pixel() { return 2./max(1.,min(uResolution.x,uResolution.y)); }
vec2 field() { return (gl_FragCoord.xy-.5*uResolution)*pixel(); }
mat2 turn(float a) { return mat2(cos(a),sin(a),-sin(a),cos(a)); }
float aa(float d,float footprint) { return 1.-smoothstep(-footprint*.55,footprint*.55,d); }
float band(float phase,float footprint) { return cos(phase)*exp(-.11*sq(min(footprint,12.))); }
// Crimped warp and weft. The higher arch hides the lower at each crossing.
vec3 lamp,eye;
float weave(vec2 uv,float fp,vec3 H,vec2 slope){
    vec2 g=uv+.24*vec2(noise(uv*.13),noise(uv*.13+14.));
    vec2 cell=floor(g+.5), f=g-cell;
    float parity=1.-2.*mod(cell.x+cell.y,2.);
    vec2 arc=sqrt(max(vec2(.0),1.-f*f*3.87));
    vec2 z=.48*arc+.23*parity*vec2(cos(PI*f.y),-cos(PI*f.x));
    float w=smoothstep(-.055,.055,z.x-z.y);
    float face=mix(f.y,f.x,w);
    float crest=mix(arc.y,arc.x,w);
    vec2 dir=mix(vec2(1,0),vec2(0,1),w);
    vec3 T=normalize(vec3(dir,dot(dir,slope)));
    float lobe=exp(-sq(dot(H,T)*3.4));
    float turnPhase=dot(g,dir)*3.6+face*14.;
    float slub=noise(cell+31.)-.5;
    float yarn=.38+.53*crest+.22*face+.12*slub+.065*band(turnPhase,fp*15.);
    yarn*=1.-.3*exp(-abs(z.x-z.y)*10.);
    return mix(yarn,.775,smoothstep(.15,.59,fp))+.21*mix(lobe,.48,smoothstep(.14,.55,fp));
}
vec3 sew(vec3 base,vec2 a,vec2 across,float fp){
    if(abs(a.x)>.036)return base;
    float along=a.y*11.+.04*sin(a.y*22.);
    float id=floor(along);
    float u=fract(along)-.5;
    float side=a.x+.003*(hash(vec2(id,round(a.x)))-.5)+u*.003;
    float tip=.272+.065*(hash(vec2(id,9.))-.5);
    float end=(abs(u)-tip)/11.;
    float radius=.0051-.0017*smoothstep(-.008,.002,end);
    float dist=length(vec2(side,max(0.,end)));
    float eyelet=length(vec2(side,end-.002));
    base*=1.-.83*exp(-sq(eyelet/.007));
    base*=1.-.57*exp(-sq(dist/.009));
    float f=clamp(side/radius,-1.,1.);
    float twist=along*TAU*6.+3.8*f;
    float ply=band(twist,fp*460.);
    float light=.23+.69*sqrt(max(0.,1.-f*f))+.29*f*dot(lamp.xy,across)+.17*ply;
    vec3 thread=vec3(.99,.71,.37)*max(.12,light)*(.83+.36*noise(vec2(side*840.,along*27.)))*(1.-.68*smoothstep(-.01,.004,end));
    return mix(base,thread,aa(dist-radius-.00035*ply,fp));
}
vec2 grid(vec2 p){
    return turn(.72)*(p+.022*sin(4.*p.yx+.5)+.009*sin(9.*p.yx+1.))/.93+vec2(.17,.47);
}
// Cross-grain gathering decays away from each line of hand quilting.
float gather(vec2 g){
    float d=fract(g.x+.5)-.5;
    vec2 u=vec2(d*5.,g.y*15.+d*3.+noise(g*6.));
    float fold=noise(u)+.48*noise(u*2.35+7.)-.74;
    return .026*fold*exp(-abs(d)*10.)*smoothstep(.0,.055,abs(d));
}
float height(vec2 p){
    vec2 g=grid(p),f=sin(PI*g);
    vec2 r=pow(f*f+.004,vec2(.31))-.181;
    float belly=r.x*r.y;
    return .046+(.276+.063*(noise(p*3.)-.5))*belly+gather(g)+gather(g.yx+vec2(0,8))+.009*(noise(p*11.)-.5);
}
float cut(float x){return .055*sin(3.*x+.4);}
float px;
vec3 top(vec2 p,float z){
    float e=.001;
    vec2 s=vec2(height(p+vec2(e,0))-height(p-vec2(e,0)),height(p+vec2(0,e))-height(p-vec2(0,e)))/(2.*e);
    vec3 N=normalize(vec3(-s,1));
    vec2 g=grid(p),f=fract(g+.5)-.5;
    float ao=.33+.67*smoothstep(.024,.146,z);
    float shadow=1.;
    for(int k=1;k<=5;k++){
        float d=.018*float(k*k);
        vec2 sampleP=p+lamp.xy*d;
        float inside=smoothstep(-.01,.022,sampleP.y-cut(sampleP.x));
        shadow=min(shadow,mix(1.,smoothstep(-.46,.42,(z+.004-height(sampleP))/d+lamp.z),inside));
    }
    float fp=px*clamp(1./max(.1,dot(eye,N)),1.,2.3);
    vec2 uv=p+.012*sin(p.yx*5.)+.007*turn(-.72)*sin(g*TAU)+.0008*s;
    // Integrate the two projected yarn axes separately over the pixel.
    // Invert the projection yScreen=.75*y+.66144*z using the local slope.
    float jac=max(.26,.75+.66144*s.y);
    vec2 dx=vec2(1.,-.66144*s.x/jac)*px*126.;
    vec2 dy=vec2(0.,px*126./jac);
    vec3 H=normalize(eye+lamp);
    float footprint=max(length(dx),length(dy));
    float yarn=.5*(weave(uv*126.+.27*dx+.15*dy,footprint,H,s)+
                   weave(uv*126.-.27*dx-.15*dy,footprint,H,s));
    vec3 cotton=vec3(.035,.123,.131)*yarn*(.69+.23*noise(p*5.)+.19*noise(uv*190.)+.14*noise(uv*415.));
    cotton=sew(cotton,vec2(f.x,g.y),vec2(.75,-.66),fp);
    cotton=sew(cotton,vec2(f.y,g.x),vec2(.66,.75),fp);
    return cotton*ao*(.33+1.24*shadow*max(dot(N,lamp),0.));
}
// Bent fibre bundles in the cut plane. Check adjoining cells for free ends.
float tufts(vec2 q,float scale){
    vec2 uv=q*scale;
    float sum=0.;
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 cell=floor(uv)+vec2(i,j);
        float seed=hash(cell);
        vec2 f=uv-cell-.5-.68*(vec2(hash(cell+8.),hash(cell-7.))-.5);
        f=turn(2.65*(seed-.5))*f;
        float curve=.19*sin(4.8*f.x+seed*31.);
        float d=abs(f.y-curve);
        float w=.042+px*scale*.52;
        sum+=(1.-smoothstep(.42,.91,abs(f.x)))*exp(-sq(d/w))*.06/w*(hash(cell+3.)-.37);
    }
    return sum;
}
vec3 scene(vec2 q){
    float x=q.x,y=cut(x),h=height(vec2(x,y)),b=-.048-.037*smoothstep(.044,.19,h);
    float v=(q.y-.75*y)/.66144;
    float loose=noise(vec2(x*380.,v*37.))-.5;
    float rim=h-.009+.007*loose;
    if(v>h){
        float lo=y,hi=(q.y-.66144*.032)/.75;
        for(int i=0;i<14;i++){
            float mid=.5*(lo+hi);
            if(.75*mid+.66144*height(vec2(x,mid))>q.y)hi=mid;
            else lo=mid;
        }
        vec2 p=vec2(x,.5*(hi+lo));
        float lip=exp(-max(0.,v-h)*220.);
        return top(p,height(p))*(1.+.29*lip)+vec3(.022,.053,.049)*lip*(loose+.51);
    }
    float t=sat((v-b)/(h-b));
    float base=b+.004*loose;
    float fringeEnd=base-.012+.009*(noise(vec2(224.*x,2.))-.5);
    vec2 wood=turn(.14)*vec2(x,(q.y+.064)/.75);
    wood.y+=.028*noise(wood*3.)+.003*noise(wood*15.);
    float grain=.49+.38*noise(wood*vec2(3.,56.))+.18*noise(wood*vec2(27.,272.))+.13*noise(wood*vec2(94.,410.));
    float gap=max(b+.085,0.);
    float reach=.11+.21*max(0.,lamp.y);
    float contact=.10+.77*smoothstep(-gap*1.3,reach,b-v);
    vec3 table=vec3(.132,.085,.057)*grain*contact;
    if(v>fringeEnd-.006){
        vec2 section=vec2(x,v);
        float fringe=tufts(section,61.);
        float pile=tufts(section+6.,113.)+.85*tufts(section+3.,74.);
        vec2 mat=vec2(x,(v-.43*(h+b))*.81+.09*v);
        mat.y+=.014*noise(section*22.)+.006*noise(section*85.);
        float clump=.32*noise(mat*vec2(32,97))+.23*noise(mat*vec2(126,256))+.23*noise(section*415.);
        float wrap=.24+.64*sin(PI*t)+.23*max(-lamp.y,0.);
        float depth=.46+.54*smoothstep(.0,.21,h-b);
        float shade=(1.-.48*exp(-max(0.,h-v)*54.))*wrap*depth*(.14+clump+.72*fringe+.54*pile);
        vec3 fluff=vec3(1.,.82,.59)*max(.036,shade);
        float cutY=max(v-rim,base-v);
        vec2 endUV=vec2(x*126.,v*120.);
        float stubs=weave(endUV,px*147.,normalize(lamp+eye),vec2(0.));
        vec3 hem=vec3(.032,.125,.125)*stubs*(.47+.32*loose+.53*fringe+.49*noise(section*410.));
        float hairs=tufts(section+12.,96.);
        vec3 edge=mix(fluff,hem,smoothstep(-.004,.003,cutY-.008*fringe-.008*hairs));
        edge+=vec3(.52,.45,.35)*max(0.,hairs)*.44;
        return mix(table,edge,smoothstep(-px,px,v-fringeEnd+.004*fringe));
    }
    return table;
}
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
void main(){
    float phase=TAU*fract(uTime/3.);
    lamp=normalize(vec3(1.22*cos(phase),-.29+.62*sin(phase),.68));
    if(uLightMode==2)lamp=normalize(vec3(-1,-.2,.18));
    if(uLightMode==3)lamp=normalize(vec3(.22,1,.36));
    eye=vec3(0,-.66144,.75);
    px=pixel()*(uCamMode==1?.39:.96);
    vec2 q=turn(-.19)*(gl_FragCoord.xy-.5*uResolution)*px+(uCamMode==1?vec2(.12,.105):vec2(0,.38));
    vec3 c=scene(q);
    c*=1.-.13*min(1.5,dot(q-.3,q-.3)*.48);
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.4545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1);
}
