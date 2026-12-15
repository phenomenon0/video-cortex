#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-textiles-lib-05-terry-cloth-loop-pile
// Woven terry towelling | raised cotton loops above a woven ground.
// WebGL2: draw a fullscreen triangle with uResolution set to the framebuffer size.
precision highp float;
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
float segment(vec2 p,vec2 a,vec2 b) {
    vec2 v=b-a;
    return length(p-a-v*sat(dot(p-a,v)/max(dot(v,v),1e-8)));
}
vec3 ground(vec2 g,float fp,vec3 L) {
    vec2 grid=g*vec2(6.,5.35714);
    grid+=.06*vec2(noise(grid*.7),noise(grid*.6+13.));
    vec2 f=fract(grid+.5)-.5;
    float parity=1.-2.*mod(dot(floor(grid+.5),vec2(1)),2.);
    vec2 z=sqrt(max(vec2(0.),.249-f*f))*.72+parity*vec2(cos(PI*f.y),-cos(PI*f.x))*.29;
    float warp=smoothstep(-.06,.06,z.y-z.x);
    float face=mix(f.x,f.y,warp);
    float roundness=sqrt(max(0.,1.-4.*face*face));
    float twist=band(19.*mix(grid.y,grid.x,warp)+9.*face,fp*140.);
    float light=dot(L,vec3(mix(vec2(face,0),vec2(0,face),warp)*1.6,roundness));
    float stripe=abs(grid.y+16.5);
    vec3 dye=mix(vec3(.44,.58,.46),vec3(.051,.18,.17),(1.-smoothstep(.52,.78,abs(stripe-1.5)))*mix(.4,1.,warp));
    float spun=noise(vec2(37.*face+7.*mix(grid.y,grid.x,warp),mix(grid.y,grid.x,warp)*2.));
    return dye*(.56+.5*spun+.38*noise(g*96.))*(.26+.42*max(light,0.)+.16*roundness+.085*twist)*(.58+.42*smoothstep(0.,.28,abs(z.x-z.y)));
}

// Orthographic depth test for a round swept yarn. Arc length transports the ply
// phase across segment boundaries; the normal is reconstructed from the tube.
struct Yarn {
    float z, coverage, side, crown, phase;
    vec3 normal, dye, axis;
};
Yarn emptyYarn() { return Yarn(-1000.,0.,0.,0.,0.,vec3(0,0,1),vec3(0),vec3(1,0,0)); }
void strand(inout Yarn hit,vec2 p,vec3 a,vec3 b,float radius,float u,float pitch,
            float fp,vec3 dye) {
    vec3 v=b-a;
    // The irregular boundary is continuous across adjoining swept segments.
    if(abs(p.x-a.x)>radius*1.8+abs(v.x) || abs(p.y-a.y)>radius*1.8+abs(v.y))return;
    radius*=.925+.09*noise(p*24.)+.067*noise(p*103.);
    float len=max(length(v),.00001);
    vec3 axis=v/len;
    float projected=max(dot(v.xy,v.xy),.0000001);
    float along=dot(p-a.xy,v.xy)/projected;
    vec2 across=vec2(-v.y,v.x)/sqrt(projected);
    float signedDistance=dot(p-a.xy,across);
    float dist=length(p-a.xy-sat(along)*v.xy);
    if(dist>radius+.61*fp) {
        if(dist>radius*1.75 || fp>radius*.42) return;
        float random=fract(u*41.327);
        float hand=random<.5?-1.:1.;
        vec2 base=mix(a.xy,b.xy,random)+across*hand*radius*.78;
        vec2 end=base+across*hand*radius*(.29+.52*random)+v.xy*.51;
        float tHair=sat(dot(p-base,end-base)/max(1e-7,dot(end-base,end-base)));
        float distanceHair=length(p-mix(base,end,tHair));
        float alpha=.29*aa(distanceHair-radius*.021*(1.-.62*tHair),fp);
        float zHair=mix(a.z,b.z,random)-radius*.21;
        if(alpha>.01 && zHair>hit.z && hit.coverage<.35)
            hit=Yarn(zHair,alpha,.5,.56,u*pitch,vec3(-.4,.5,.76),dye,axis);
        return;
    }
    // Front intersection of an orthographic ray with the infinite cylinder.
    // Beyond a segment end the spherical cap closes the sweep continuously.
    float height=sqrt(max(0.,radius*radius-signedDistance*signedDistance))*len/sqrt(projected);
    float t=along+height*v.z/(len*len);
    float z=a.z+along*v.z+height;
    if(t<0. || t>1.) {
        t=sat(t);
        vec3 end=a+t*v;
        vec2 radial=p-end.xy;
        z=end.z+sqrt(max(0.,radius*radius-dot(radial,radial)));
    }
    float coverage=aa(dist-radius,fp);
    if(coverage<.002) return;
    // Fractional edge samples must not punch holes in a solid lower strand.
    float depth=z-(1.-coverage)*radius;
    // Resolve the silhouette against the backing only at a genuine gap.
    // Preserve full opacity where a near edge passes over a solid arc.
    if(depth<=hit.z) {
        if(coverage>.9 && hit.coverage>.34)hit.coverage=1.;
        return;
    }
    if(hit.coverage>.85){
        if(coverage<.4)return;
        coverage=1.;
    }
    vec3 n=normalize(vec3(p,z)-(a+t*v)+vec3(0.,0.,.000001));
    float side=clamp(dot(n.xy,across),-1.,1.);
    float helix=(u+t*len)*pitch+3.*asin(side);
    n=normalize(n+vec3(across,0.)*.19*sin(helix)*exp(-.10*sq(min(pitch*fp,10.))));
    hit=Yarn(depth,coverage,side,max(0.,n.z),helix,n,dye,axis);
}
uniform float uTime;
uniform int uCamMode, uLightMode;
// Filmic curve by Krzysztof Narkowicz.
vec3 film(vec3 x){return clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.);}
void main(){
    float phase=TAU*fract(uTime/3.);
    vec3 L=normalize(vec3(-.88*cos(phase),.55+.35*sin(phase),.78+.32*sin(phase)));
    if(uLightMode==2)L=normalize(vec3(-1,.2,.12));
    if(uLightMode==3)L=normalize(vec3(.2,.95,-.48));
    float zoom=uCamMode==1?1.95:10.8;
    float fp=pixel()*zoom;
    vec2 p=turn(-.32)*field()*zoom;
    // Cylindrical sag across warp. Integrate ds/dx to second order.
    float bend=.44*p.x+.7;
    float slope=.43*cos(bend);
    p.y-=.61*sin(bend)+.1*sin(.78*p.x+.16*p.y);
    p.x+=.046*(p.x+sin(2.*bend)/.88);
    L.xz=turn(-atan(slope))*L.xz;
    float valley=.68+.32*smoothstep(-1.,.62,sin(bend));
    if(uCamMode==1)p.y-=.83;
    float tilt=.62, co=sqrt(1.-tilt*tilt);
    vec2 g=p/vec2(1.,co);
    float base=-tilt*g.y;
    Yarn H=emptyYarn();
    float shadow=1., blocker=-100., surround=-100.;
    for(int j=-5;j<=2;j++){
        float row=floor(g.y/.56+.5)+float(j);
        if(row>=-7. && row<=-4.) continue;
        float off=.5*mod(row,2.);
        if(abs(row*.56*co-p.y+.6)>1.55)continue;
        for(int i=-2;i<=2;i++){
            vec2 id=vec2(floor(g.x-off+.5)+float(i),row);
            if(abs(id.x+off-p.x)>1.96)continue;
            float s=hash(id), h=hash(id+17.), w=hash(id-31.);
            vec2 root=vec2(id.x+off+.04*(h-.5),row*.56+.12*(w-.5));
            float nap=noise(root*.36+1.);
            float press=smoothstep(.43,.82,nap);
            float lean=1.27*(noise(root*.44+6.)-.5)+.72*(w-.5);
            float roll=hash(id+29.)-.5;
            float height=(.98+.62*s)*(1.-.31*press)-.21*abs(lean);
            if(row==-8. || row==-3.)height*=.78;
            float radius=.144+.026*h+.018*press;
            shadow=min(shadow,.2+.8*smoothstep(.09,.43,length(vec2(abs(g.x-root.x)-.285,g.y-root.y))));
            vec3 dye=mix(vec3(.25,.46,.39),vec3(.48,.68,.54),h);
            if(row==-8. ||row==-3.)dye=vec3(.045,.17,.16);
            if(abs(root.x-p.x)>1.9 || p.y-root.y*co>2.05 || p.y-root.y*co<-.8) continue;
            vec3 a=vec3(0);
            float u=w;
            for(int k=0;k<=26;k++){
                float t=float(k)/26., angle=PI*t, lift=sin(angle);
                float x=root.x-.285*cos(angle)+lift*(lean-(.085+.18*roll)*sin(2.*angle)+.063*sin(3.*angle+w*TAU));
                float y=root.y+lift*(.43*(h-.5)+.46*roll*sin(2.*angle)+.36*press);
                float z=height*lift-.185*(1.-lift);
                vec3 b=vec3(x,co*y+tilt*z,co*z-tilt*y);
                if(k>0){
                    // Soft local horizon along the key, plus a short ambient kernel.
                    vec2 v=b.xy-a.xy;
                    vec2 q=p+.35*L.xy-a.xy;
                    float f=sat(dot(q,v)/max(dot(v,v),1.e-8));
                    float d=length(q-f*v);
                    shadow=min(shadow,.36+.64*smoothstep(radius,radius+.35,d));
                    blocker=max(blocker,mix(a.z,b.z,f)+radius-2.95*max(0.,d-radius*.53));
                    surround=max(surround,b.z+radius-1.95*max(0.,length(p-b.xy)-radius));
                    strand(H,p,a,b,radius*(.76+.24*smoothstep(0.,.57,lift)),u,24.,fp,dye);
                    u+=length(b-a);
                }
                a=b;
            }
        }
    }
    vec3 c=ground(g,fp,L)*shadow*(.25+.65*exp(-sq((g.y+2.95)*.91)));
    if(H.coverage>0.){
        float lift=(H.z-base)*co;
        float ao=.13+.87*smoothstep(.05,1.43,lift+.24*smoothstep(.45,.83,noise(g*.36+1.)));
        float visibility=1.-.72*smoothstep(.01,.32,blocker-H.z-.35*L.z);
        ao*=1.-.42*smoothstep(.015,.34,surround-H.z);
        float spin=H.phase+.59*sin(H.phase*1.37+H.side*3.);
        float cotton=spin*3.7+23.*H.side;
        float fuzz=mix(noise(vec2(cotton*1.6,H.phase*.72)),noise(vec2(cotton*.87+noise(p*34.)*2.,H.phase*2.1)),.46);
        fuzz=mix(.5,fuzz,1.-.65*smoothstep(.009,.055,fp));
        float grain=mix(noise(p*86.),noise(p*31.),smoothstep(.009,.064,fp));
        vec3 T=normalize(H.axis+.59*cross(H.normal,H.axis));
        vec3 N=normalize(H.normal+cross(H.normal,T)*(.17*sin(spin)+.33*(fuzz-.5)));
        vec3 halfV=normalize(L+vec3(0,0,1));
        float sheen=pow(max(0.,1.-sq(dot(T,halfV))),7.);
        float light=sat(.14+.86*dot(N,L));
        float rim=sq(1.-H.crown);
        float ply=band(H.phase,fp*27.);
        float fiber=noise(vec2(H.phase*1.7,H.side*29.));
        vec3 yarn=H.dye*(.21+(1.18*light+.19*sheen)*visibility)*ao*(.48+.14*ply+.16*fiber+.58*fuzz+.30*grain);
        yarn+=vec3(.86,.98,.89)*ao*rim*(.12+.24*sheen)*grain;
        c=mix(c,yarn,H.coverage*smoothstep(-fp,.06+fp,lift));
    }
    c=pow(film(c*valley),vec3(.45455));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
