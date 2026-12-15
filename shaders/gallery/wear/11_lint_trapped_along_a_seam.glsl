#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-wear-lib-11-lint-trapped-along-a-seam
// Macro view of staple fibres caught in a folded, topstitched denim seam.
// uResolution in framebuffer pixels.
precision highp float;
precision highp int;
uniform float uTime;
uniform int uCamMode,uLightMode;
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
uniform vec2 uResolution;
out vec4 fragColor;

float hash(vec2 v) {
    vec3 p=fract(v.xyx*vec3(.1031,.1030,.0973));
    p+=dot(p,p.yzx+33.33);
    return fract((p.x+p.y)*p.z);
}

vec2 hash2(vec2 p) {
    return vec2(hash(p),hash(p+vec2(52.4,17.8)));
}

float noise2(vec2 p) {
    vec2 i=floor(p), f=fract(p);
    f=f*f*(3.0-2.0*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.0),f.x),f.y);
}

float fbm(vec2 p) {
    mat2 octave=mat2(1.73,1.12,-1.12,1.73);
    float value=0.0, weight=.53;
    for(int i=0;i<4;i++){
        value+=weight*noise2(p); p=octave*p+vec2(9.4,17.1); weight*=.50;
    }
    return value;
}

float sq(float v) { return v*v; }

float gauss(float v) { return exp(-v*v); }

mat2 rot(float a) { return mat2(cos(a),sin(a),-sin(a),cos(a)); }

// Millimetres, in a local frame along the topstitch.
const float tau=6.2831853;
float px;
vec3 L,H;
float mask(float d,float r){return 1.-smoothstep(r-.65*px,r+.65*px,d);}
float diffuse(vec3 n){return .19+1.05*max(0.,dot(n,L));}

vec3 denim(vec2 q,vec2 slope,float wear){
    vec2 w=rot(-.15)*q*vec2(4.8,3.95);
    w+=.61*vec2(noise2(w*.29),noise2(w*.25+7.))+.154*vec2(noise2(w*1.3),noise2(w*1.6+8.));
    float fuzz=fbm(w*vec2(6.,3.));
    w+=vec2(.12,.09)*(fuzz-.5);
    vec2 i=floor(w), f=fract(w)-.5;
    float a=mod(w.y-i.x+1.5,4.)-2.;
    float b=mod(w.x-i.y+1.5,4.)-2.;
    // Each dyed end floats over three picks, ducks under the fourth.
    float wh=.48-.78*f.x*f.x-.63*gauss(a/.58);
    float ph=.23-.55*f.y*f.y-.41*(1.-gauss(b/.71));
    float warp=smoothstep(-.16,.16,wh-ph);
    float slub=noise2(vec2(i.x,w.y*.16));
    float pick=noise2(vec2(w.x*.3,i.y));
    vec2 st=mix(w.yx,w,warp);
    float hairs=noise2(vec2(st.x*17.+4.*st.y,st.y*2.));
    float spin=sin(22.*st.x+10.*st.y+3.*noise2(st*2.));
    float h=max(wh,ph);
    vec2 grad=rot(.54)*mix(vec2(-1.2*b*gauss(b/.71),-1.1*f.y),
         vec2(-1.56*f.x,2.8*a*gauss(a/.58)),warp)*.64;
    grad+=vec2(hairs-.5,fuzz-.5)*.65;
    vec3 n=normalize(vec3(-rot(-.39)*grad-slope,1.));
    vec3 dye=mix(vec3(.012,.031,.075),vec3(.074,.151,.246),slub*slub+.56*wear+.13*fuzz);
    vec3 c=mix(vec3(.086,.139,.178)*(.49+.73*pick),dye,warp);
    float glint=gauss(dot(H.xy,mix(vec2(1.,0.),vec2(0.,1.),warp))/.52);
    float nap=smoothstep(.56,.83,fuzz);
    float focus=gauss((q.y-.44)*.46);
    c=mix(vec3(.029,.066,.122),c,.46+.54*focus);
    c+=nap*vec3(.084,.076,.064);
    vec3 woven=(c*diffuse(n)+.017*glint*pow(max(dot(n,H),0.),7.))*
      (.39+1.24*h)*(.34+.68*hairs+.12*spin+.56*fuzz);
    // Beyond the focal strip, integrate the small-scale yarn contrast.
    vec3 base=vec3(.029,.063,.114)*diffuse(normalize(vec3(-slope,1.)))*(.76+.42*noise2(w*.3));
    return mix(base,woven,.21+.79*focus);
}

vec3 lint(vec2 q,vec3 col){
    if(abs(q.y) > 2.6)return col;
    float cell=floor(q.x/2.6+.5);
    for(int k=-1;k<=1;k++){
        float id=cell+float(k);
        // A compressed wad, a neighbouring snag and scattered bridging hairs.
        for(int group=0;group<3;group++){
            float g=float(group);
            float size=id==0.?1.:.08+.90*hash(vec2(id,8.));
            if(id==1. || id==-2.)size*=.36;
            if(group==1)size=.36+.25*hash(vec2(id,37.));
            if(group==2)size=.90;
            vec2 root=vec2(2.6*id+.94*(hash(vec2(id,1.))-.5),-.06-.19*size);
            if(group==1) root+=vec2(-.95,.06);
            if(group==2) root=vec2(id*2.6,-.07);
            vec2 d=q-root;
            float core=length(d/vec2(.75,.37))/size;
            if(group!=2)col*=1.-.80*gauss(core);
            if(length(d)>2.45*size+.06)continue;
            int count=group==2?35:int(42.+138.*size);
            for(int j=0;j<count;j++){
                vec2 seed=vec2(id+14.+g*35.,float(j));
                float layer=float(j)/float(count);;
                float r=hash(seed+1.3), v=hash(seed+5.2);
                vec2 offset=(hash2(seed+4.4)-.5)*vec2(1.19,.48);
                float len=(.22+1.17*r*r)*size;
                if(group==2){
                    offset*=vec2(2.33,.47);
                    len=.12+.69*r;
                }
                vec2 p=d-offset*size;
                if(dot(p,p)>sq(len*1.10+.10))continue;
                float angle=(hash(seed+7.)-.5)*3.8*(1.-.58*r);
                mat2 tr=rot(-angle);
                p=tr*p;
                float bend=(v-.5)*5.74;
                float curvature=bend/len;
                float x=p.x, y=p.y;
                if(abs(curvature*x)+abs(1.-curvature*y)<.00001)continue;
                float u=abs(bend)<.0001?x/len:atan(curvature*x,1.-curvature*y)/bend;
                u=clamp(u,-1.,1.);
                float dist=(2.*y-curvature*dot(p,p))/(1.+length(vec2(curvature*x,1.-curvature*y)));
                dist-=len*(.060*sin(8.*u+39.*v)+.014*sin(17.*u+18.*r));
                float endcap=max(0.,abs(u)-.90)*len;
                float width=(.003+.006*hash(seed+9.))*(1.-.65*pow(abs(u),4.));
                float sd=length(vec2(dist,endcap));
                float fade=1.-smoothstep(.82,1.,abs(u));
                float alpha=mask(sd,width)*(group==2?.66:.98)*min(1.,3.5*width/px);
                vec2 normal=rot(angle+bend*u)*vec2(0.,1.);
                float occl=gauss((dist+.023*dot(normal,L.xy))/.026)*gauss(endcap/.023);
                col*=1.-.15*occl*fade;
                float shine=sqrt(max(0.,1.-sq(dot(vec2(normal.y,-normal.x),H.xy))));
                vec3 fibre=mix(vec3(.08,.118,.167),vec3(.72,.63,.48),hash(seed+17.));
                float light=(.19+1.12*layer)*(.61+.79*L.z+.46*dot(normal,L.xy)*clamp(dist/width,-1.,1.));
                col=mix(col,(fibre*light+.25*pow(shine,18.)*layer)*(.73+.27*gauss(u)),alpha*fade);
            }
        }
    }
    return col;
}
void main(){
    float t=tau*fract(uTime/3.);
    px=(uCamMode==1?4.45:11.)/uResolution.y;
    vec2 screen=(gl_FragCoord.xy-.5*uResolution)*px;
    vec2 q=rot(-.39)*screen+vec2(0.,.27);
    q.y-=.28*sin(.57*q.x)+.17*(noise2(vec2(q.x*1.4,2.))-.5);
    float x=q.x+.154*sin(2.*q.x);
    float s=mod(x,3.15), y=q.y-1.23-.05*sin(3.*x);
    float end=min(s,3.15-s);
    float hole=length(vec2(end*.79,y));
    float arch=smoothstep(.01,.29,end);
    y-=.046*arch;
    float edge=q.y+.043*(noise2(vec2(9.*x,0.))-.5);
    float ridge=gauss((edge-.66)/.94);
    float wrinkle=fbm(q*vec2(.71,.37));
    float height=.71*ridge+.36*smoothstep(-.06,.37,edge)-.17*gauss(hole/.32)+.59*wrinkle;
    vec2 slope=rot(-.39)*vec2(dFdx(height),dFdy(height))/px;
    L=normalize(vec3(1.37*cos(t)-.071*q.x,.43+.86*sin(t),.84+.19*cos(t)));
    if(uLightMode==2)L=normalize(vec3(-1.,-.55,.24));
    if(uLightMode==3)L=normalize(vec3(.28,1.,.25));
    H=normalize(L+vec3(0,0,1));
    vec2 uv=q+vec2(.04*wrinkle,.24*ridge+-.08*min(.0,edge)+.26*smoothstep(.0,.28,edge));
    uv+=.067*gauss(hole/.45)*vec2(sign(1.575-s)*end,y);
    vec3 c=denim(uv,slope,ridge);
    c*=.83+.3*wrinkle+.41*ridge;
    c*=1.-.79*gauss(min(0.,edge)/(.28+.79*max(L.y,0.)))*(1.-smoothstep(.0,.3,edge));
    c*=1.-.92*gauss(hole/.21);
    float rad=(.139+.009*sin(s*36.+2.*y)+.012*(noise2(q*28.)-.5))*(.015+.985*arch);
    c*=1.-.78*gauss((y+.11*L.y)/.157);
    float side=clamp(y/rad,-1.,1.);
    float twist=36.*s+3.3*asin(side);
    vec3 n=normalize(vec3(.28*sin(twist)+.63*(1.-arch)*sign(1.57-s),side,sqrt(max(.001,1.-side*side))));
    float filament=noise2(vec2(68.*y+22.*s,s*4.));
    vec3 thread=(vec3(.37,.149,.043)*diffuse(n)+.19*pow(max(0.,dot(n,H)),14.))*
        (.04+.96*arch)*(.45+.45*filament+.23*cos(twist)+.49*noise2(vec2(117.*y+32.*s,7.*s)));
    c=mix(c,thread,mask(abs(y),rad));
    c=lint(q,c);
    c*=.86+.41*gauss((q.x-4.2*cos(t))/3.7)-.28*min(1.,length(screen)*.12);
    c=max(c,vec3(.0035));
    c=clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.);
    c=pow(c,vec3(.4545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
